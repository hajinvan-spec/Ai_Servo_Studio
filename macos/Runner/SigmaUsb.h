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

// Read the 16-byte Sigma-7 model string. No operation can write a register.
SigmaUsbResult SigmaUsbReadModel(uint8_t station, char model[17]);
