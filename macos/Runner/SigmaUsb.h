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

// Model string and raw feedback speed, alarm, status, and reference speed.
SigmaUsbResult SigmaUsbReadSnapshot(uint8_t station, char model[17], uint16_t words[4]);

#define SIGMA_USB_PARAMETER_COUNT 12

typedef struct {
  uint16_t number;
  uint32_t raw;
  uint8_t size;
} SigmaUsbParameter;

SigmaUsbResult SigmaUsbReadParameters(
    uint8_t station, char model[17], SigmaUsbParameter parameters[SIGMA_USB_PARAMETER_COUNT]);
