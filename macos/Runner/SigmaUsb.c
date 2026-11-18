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

static SigmaUsbResult readModel(
    IOUSBInterfaceInterface245 **interface, uint8_t station, char model[17]) {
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

  // MEMOBUS 42h/01h, eight 16-bit words at model register C800h.
  uint8_t request[] = {station, 0x42, 0xFF, 0, 1, 0x12, 0, 8, 0x80, 1, 0x90, 0, 0, 0};
  uint16_t crc = crc16(request, sizeof(request) - 2);
  request[12] = crc & 0xFF;
  request[13] = crc >> 8;
  if ((*interface)->WritePipeTO(interface, output, request, sizeof(request), 250, 350) != kIOReturnSuccess) {
    return SigmaUsbUnavailable;
  }

  uint8_t response[64] = {0};
  UInt32 used = 0;
  while (used < 26) {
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

  if (used != 26 || memcmp(request, response, 8) != 0 ||
      crc16(response, 24) != (response[24] | (response[25] << 8))) {
    return SigmaUsbInvalidResponse;
  }
  size_t length = 0;
  while (length < 16 && response[8 + length] != 0) {
    uint8_t character = response[8 + length];
    if (character < 32 || character > 126) return SigmaUsbInvalidResponse;
    model[length++] = (char)character;
  }
  while (length && model[length - 1] == ' ') --length;
  model[length] = '\0';
  return length && strncmp(model, "SGD7", 4) == 0 ? SigmaUsbSuccess : SigmaUsbInvalidResponse;
}

SigmaUsbResult SigmaUsbReadModel(uint8_t station, char model[17]) {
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
    status = readModel(interface, station, model);
    (*interface)->USBInterfaceClose(interface);
  }
  (*interface)->Release(interface);
  return status;
}
