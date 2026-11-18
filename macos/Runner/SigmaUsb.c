#include "SigmaUsb.h"

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/usb/IOUSBLib.h>
#include <string.h>

static uint16_t crc16(const uint8_t *bytes, size_t length) {
  uint16_t crc = 0xFFFF;
  for (size_t i = 0; i < length; ++i) {
    crc ^= bytes[i];
    for (int bit = 0; bit < 8; ++bit) {
      crc = (crc & 1) ? (crc >> 1) ^ 0xA001 : crc >> 1;
    }
  }
  return crc;
}

static int numberProperty(io_service_t service, CFStringRef name) {
  CFTypeRef value = IORegistryEntryCreateCFProperty(service, name, kCFAllocatorDefault, 0);
  if (!value) return -1;
  int number = -1;
  if (CFGetTypeID(value) == CFNumberGetTypeID()) {
    CFNumberGetValue(value, kCFNumberIntType, &number);
  }
  CFRelease(value);
  return number;
}

static IOUSBInterfaceInterface245 **getInterface(io_service_t service) {
  IOCFPlugInInterface **plugin = NULL;
  SInt32 score = 0;
  IOReturn result = IOCreatePlugInInterfaceForService(
      service, kIOUSBInterfaceUserClientTypeID, kIOCFPlugInInterfaceID, &plugin, &score);
  if (result != kIOReturnSuccess || !plugin) return NULL;
  IOUSBInterfaceInterface245 **interface = NULL;
  (*plugin)->QueryInterface(
      plugin, CFUUIDGetUUIDBytes(kIOUSBInterfaceInterfaceID245), (LPVOID *)&interface);
  IODestroyPlugInInterface(plugin);
  return interface;
}

static SigmaUsbResult exchange(
    IOUSBInterfaceInterface245 **interface, UInt8 output, UInt8 input,
    uint8_t *request, size_t requestLength, uint8_t *data, UInt32 payload) {
  uint16_t crc = crc16(request, requestLength - 2);
  request[requestLength - 2] = crc & 0xFF;
  request[requestLength - 1] = crc >> 8;
  if ((*interface)->WritePipeTO(interface, output, request, (UInt32)requestLength, 250, 350) != kIOReturnSuccess) {
    return SigmaUsbUnavailable;
  }

  uint8_t response[64] = {0};
  const UInt32 expected = 10u + payload;
  UInt32 used = 0;
  for (int fragment = 0; used < expected && fragment < 4; ++fragment) {
    UInt32 received = sizeof(response) - used;
    IOReturn result = (*interface)->ReadPipeTO(
        interface, input, response + used, &received, 350, 500);
    if (result == kIOReturnTimeout || result == kIOUSBTransactionTimeout) {
      return used == 0 ? SigmaUsbNoResponse : SigmaUsbInvalidResponse;
    }
    if (result != kIOReturnSuccess) return SigmaUsbUnavailable;
    if (received == 0 || received > sizeof(response) - used) return SigmaUsbInvalidResponse;
    used += received;
    if (used >= 8 && response[1] == 0xC2) {
      if (used <= 14 && response[0] == request[0] &&
          crc16(response, used - 2) == (response[used - 2] | (response[used - 1] << 8))) {
        return SigmaUsbRejected;
      }
      if (used >= 14) return SigmaUsbInvalidResponse;
    }
  }

  if (used != expected || memcmp(request, response, payload ? 8 : 6) != 0 ||
      crc16(response, expected - 2) != (response[expected - 2] | (response[expected - 1] << 8))) {
    return SigmaUsbInvalidResponse;
  }
  if (payload) memcpy(data, response + 8, payload);
  return SigmaUsbSuccess;
}

static SigmaUsbResult readWords(
    IOUSBInterfaceInterface245 **interface, UInt8 output, UInt8 input,
    uint8_t station, uint16_t reg, uint8_t count, uint8_t *data) {
  uint32_t address = 0x80000000u + 2u * reg;
  uint8_t request[] = {station, 0x42, 0xFF, 0, 1, 0x12, 0, count,
                       address >> 24, address >> 16, address >> 8, address, 0, 0};
  return exchange(interface, output, input, request, sizeof(request), data, 2u * count);
}

typedef struct {
  uint16_t number;
  uint16_t expected;
  uint16_t value;
} ParameterChange;

static SigmaUsbResult applyParameter(
    IOUSBInterfaceInterface245 **interface, UInt8 output, UInt8 input,
    uint8_t station, const ParameterChange *change) {
  uint8_t current[2];
  SigmaUsbResult result = readWords(interface, output, input, station, change->number, 1, current);
  if (result != SigmaUsbSuccess) return result;
  if ((current[0] << 8 | current[1]) != change->expected) return SigmaUsbValueChanged;
  if (change->value == change->expected) return SigmaUsbSuccess;

  uint8_t status[2];
  result = readWords(interface, output, input, station, 0xE51B, 1, status);
  if (result != SigmaUsbSuccess) return result;
  uint8_t signals[4];
  result = readWords(interface, output, input, station, 0xE110, 2, signals);
  if (result != SigmaUsbSuccess) return result;
  if (status[1] != 6 || (signals[3] & 1)) return SigmaUsbDriveActive;

  // MEMOBUS consecutive write to the user parameter address, then read it back.
  const uint32_t address = 0x80000000u + 2u * change->number;
  uint8_t request[] = {station, 0x42, 0xFF, 0, 2, 0x12, 0, 1,
                       address >> 24, address >> 16, address >> 8, address,
                       change->value >> 8, change->value, 0, 0};
  result = exchange(interface, output, input, request, sizeof(request), NULL, 0);
  if (result == SigmaUsbRejected) return result;
  if (result != SigmaUsbSuccess) return SigmaUsbUnverifiedWrite;
  result = readWords(interface, output, input, station, change->number, 1, current);
  if (result != SigmaUsbSuccess || (current[0] << 8 | current[1]) != change->value) {
    return SigmaUsbUnverifiedWrite;
  }
  return SigmaUsbSuccess;
}

static SigmaUsbResult readDevice(
    IOUSBInterfaceInterface245 **interface, uint8_t station,
    char model[17], uint16_t *words, SigmaUsbParameter *parameters,
    const ParameterChange *change) {
  UInt8 count = 0, output = 0, input = 0;
  if ((*interface)->GetNumEndpoints(interface, &count) != kIOReturnSuccess) {
    return SigmaUsbUnavailable;
  }
  for (UInt8 pipe = 1; pipe <= count; ++pipe) {
    UInt8 direction, number, type, interval;
    UInt16 packetSize;
    if ((*interface)->GetPipeProperties(
            interface, pipe, &direction, &number, &type, &packetSize, &interval) != kIOReturnSuccess ||
        type != kUSBBulk) continue;
    if (direction == kUSBOut && number == 2) output = pipe;
    if (direction == kUSBIn && number == 1) input = pipe;
  }
  if (!input || !output) return SigmaUsbUnavailable;

  // Fixed read-only registers from the Sigma-7 Android monitor and identity queries.
  uint8_t identity[16];
  SigmaUsbResult result = readWords(interface, output, input, station, 0xC800, 8, identity);
  if (result != SigmaUsbSuccess) return result;
  size_t length = 0;
  while (length < 16 && identity[length] != 0) {
    uint8_t character = identity[length];
    if (character < 32 || character > 126) return SigmaUsbInvalidResponse;
    model[length++] = (char)character;
  }
  while (length && model[length - 1] == ' ') --length;
  model[length] = '\0';
  if (strncmp(model, "SGD7", 4) != 0) return SigmaUsbInvalidResponse;

  if (change) {
    if (strcmp(model, "SGD7S-R90A20A") != 0) return SigmaUsbInvalidResponse;
    return applyParameter(interface, output, input, station, change);
  }

  if (parameters) {
    if (strcmp(model, "SGD7S-R90A20A") != 0) return SigmaUsbInvalidResponse;
    static const struct { uint16_t number; uint8_t size; } definitions[SIGMA_USB_PARAMETER_COUNT] = {
#include "SigmaUsbParameters.inc"
    };
    for (size_t index = 0; index < SIGMA_USB_PARAMETER_COUNT; ++index) {
      uint8_t data[4];
      const uint8_t size = definitions[index].size;
      const uint16_t number = definitions[index].number;
      result = readWords(interface, output, input, station, number, size / 2, data);
      if (result == SigmaUsbRejected) {
        parameters[index] = (SigmaUsbParameter){.number = number, .size = size};
        continue;
      }
      if (result != SigmaUsbSuccess) return result;
      uint32_t raw = (uint32_t)(data[0] << 8 | data[1]);
      if (size == 4) raw |= ((uint32_t)(data[2] << 8 | data[3])) << 16;
      parameters[index] = (SigmaUsbParameter){.number = number, .raw = raw, .size = size, .available = 1};
    }
  } else {
    uint8_t speeds[4];
    result = readWords(interface, output, input, station, 0xE000, 2, speeds);
    if (result != SigmaUsbSuccess) return result;
    words[0] = (uint16_t)(speeds[0] << 8 | speeds[1]);
    words[3] = (uint16_t)(speeds[2] << 8 | speeds[3]);

    const uint16_t registers[] = {0xE50A, 0xE51B};
    for (size_t index = 0; index < sizeof(registers) / sizeof(registers[0]); ++index) {
      uint8_t word[2];
      result = readWords(interface, output, input, station, registers[index], 1, word);
      if (result != SigmaUsbSuccess) return result;
      words[index + 1] = (uint16_t)(word[0] << 8 | word[1]);
    }
  }
  return SigmaUsbSuccess;
}

static SigmaUsbResult readUsb(uint8_t station, char model[17], uint16_t *words, SigmaUsbParameter *parameters,
    const ParameterChange *change) {
  if (station == 0 || station >= 0xF0) return SigmaUsbInvalidResponse;
  io_iterator_t devices = 0;
  if (IOServiceGetMatchingServices(
          kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &devices) != kIOReturnSuccess) {
    return SigmaUsbUnavailable;
  }

  io_service_t device = 0;
  for (io_service_t candidate; (candidate = IOIteratorNext(devices));) {
    if (numberProperty(candidate, CFSTR("idVendor")) != 0x137C ||
        numberProperty(candidate, CFSTR("idProduct")) != 0x0250) {
      IOObjectRelease(candidate);
      continue;
    }
    if (device) {
      IOObjectRelease(candidate);
      IOObjectRelease(device);
      IOObjectRelease(devices);
      return SigmaUsbMultipleDevices;
    }
    device = candidate;
  }
  IOObjectRelease(devices);
  if (!device) return SigmaUsbNotFound;

  io_iterator_t children = 0;
  IOReturn result = IORegistryEntryGetChildIterator(device, kIOServicePlane, &children);
  IOObjectRelease(device);
  if (result != kIOReturnSuccess) return SigmaUsbUnavailable;
  IOUSBInterfaceInterface245 **interface = NULL;
  for (io_service_t child; (child = IOIteratorNext(children));) {
    if (IOObjectConformsTo(child, "IOUSBHostInterface") &&
        numberProperty(child, CFSTR("bInterfaceNumber")) == 0) {
      interface = getInterface(child);
    }
    IOObjectRelease(child);
    if (interface) break;
  }
  IOObjectRelease(children);
  if (!interface) return SigmaUsbUnavailable;

  SigmaUsbResult status = SigmaUsbUnavailable;
  // Use the ordinary open, without seizing an interface from another process.
  if ((*interface)->USBInterfaceOpen(interface) == kIOReturnSuccess) {
    status = readDevice(interface, station, model, words, parameters, change);
    (*interface)->USBInterfaceClose(interface);
  }
  (*interface)->Release(interface);
  return status;
}

SigmaUsbResult SigmaUsbReadSnapshot(uint8_t station, char model[17], uint16_t words[4]) {
  return readUsb(station, model, words, NULL, NULL);
}

SigmaUsbResult SigmaUsbReadParameters(
    uint8_t station, char model[17], SigmaUsbParameter parameters[SIGMA_USB_PARAMETER_COUNT]) {
  return readUsb(station, model, NULL, parameters, NULL);
}

SigmaUsbResult SigmaUsbWriteParameter(
    uint8_t station, uint16_t number, uint16_t expected, uint16_t value) {
  // Numeric tuning settings cross-checked against the Sigma-7S product manual.
  static const struct { uint16_t min, max; } ranges[] = {
    {10, 20000}, {15, 51200}, {10, 20000}, {0, 20000}
  };
  if (number < 0x100 || number > 0x103 ||
      value < ranges[number - 0x100].min || value > ranges[number - 0x100].max) {
    return SigmaUsbInvalidResponse;
  }
  char model[17];
  const ParameterChange change = {number, expected, value};
  return readUsb(station, model, NULL, NULL, &change);
}
