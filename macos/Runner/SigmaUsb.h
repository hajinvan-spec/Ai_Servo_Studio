#include <stddef.h>
#include <stdint.h>

typedef enum {
  SigmaUsbSuccess = 0,
  SigmaUsbNotFound,
  SigmaUsbMultipleDevices,
  SigmaUsbUnavailable,
  SigmaUsbNoResponse,
  SigmaUsbInvalidResponse
} SigmaUsbResult;

// Model string and raw speed, alarm, and status words, in that order.
SigmaUsbResult SigmaUsbReadSnapshot(uint8_t station, char model[17], uint16_t words[3]);
