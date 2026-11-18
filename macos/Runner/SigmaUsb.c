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

static SigmaUsbResult readWords(
    IOUSBInterfaceInterface245 **interface, UInt8 output, UInt8 input,
    uint8_t station, uint16_t reg, uint8_t count, uint8_t *data) {
  uint32_t address = 0x80000000u + 2u * reg;
  uint8_t request[] = {station, 0x42, 0xFF, 0, 1, 0x12, 0, count,
                       address >> 24, address >> 16, address >> 8, address, 0, 0};
  uint16_t crc = crc16(request, sizeof(request) - 2);
  request[12] = crc & 0xFF;
  request[13] = crc >> 8;
  if ((*interface)->WritePipeTO(interface, output, request, sizeof(request), 250, 350) != kIOReturnSuccess) {
    return SigmaUsbUnavailable;
  }

  uint8_t response[64] = {0};
  const UInt32 payload = 2u * count;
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
    if (used >= 2 && (response[1] & 0x80)) return SigmaUsbInvalidResponse;
  }

  if (used != expected || memcmp(request, response, 8) != 0 ||
      crc16(response, expected - 2) != (response[expected - 2] | (response[expected - 1] << 8))) {
    return SigmaUsbInvalidResponse;
  }
  memcpy(data, response + 8, payload);
  return SigmaUsbSuccess;
}

static SigmaUsbResult readDevice(
    IOUSBInterfaceInterface245 **interface, uint8_t station,
    char model[17], uint16_t *words, SigmaUsbParameter *parameters) {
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

  if (parameters) {
    if (strcmp(model, "SGD7S-R90A20A") != 0) return SigmaUsbInvalidResponse;
    static const struct { uint16_t number; uint8_t size; } definitions[SIGMA_USB_PARAMETER_COUNT] = {
      {0x000, 2}, {0x100, 2}, {0x101, 2}, {0x102, 2}, {0x103, 2}, {0x104, 2},
      {0x105, 2}, {0x106, 2}, {0x109, 2}, {0x10A, 2}, {0x10B, 2}, {0x212, 4}
    };
    for (size_t index = 0; index < SIGMA_USB_PARAMETER_COUNT; ++index) {
      uint8_t data[4];
      const uint8_t size = definitions[index].size;
      const uint16_t number = definitions[index].number;
      result = readWords(interface, output, input, station, number, size / 2, data);
      if (result != SigmaUsbSuccess) return result;
      uint32_t raw = (uint32_t)(data[0] << 8 | data[1]);
      if (size == 4) raw |= ((uint32_t)(data[2] << 8 | data[3])) << 16;
      parameters[index] = (SigmaUsbParameter){.number = number, .raw = raw, .size = size};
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

static SigmaUsbResult readUsb(uint8_t station, char model[17], uint16_t *words, SigmaUsbParameter *parameters) {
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
    status = readDevice(interface, station, model, words, parameters);
    (*interface)->USBInterfaceClose(interface);
  }
  (*interface)->Release(interface);
  return status;
}

SigmaUsbResult SigmaUsbReadSnapshot(uint8_t station, char model[17], uint16_t words[4]) {
  return readUsb(station, model, words, NULL);
}

SigmaUsbResult SigmaUsbReadParameters(
    uint8_t station, char model[17], SigmaUsbParameter parameters[SIGMA_USB_PARAMETER_COUNT]) {
  return readUsb(station, model, NULL, parameters);
}
