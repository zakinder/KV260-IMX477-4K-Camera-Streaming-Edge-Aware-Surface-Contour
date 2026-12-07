#ifndef REV3_CAMERA_SERVICE_H
#define REV3_CAMERA_SERVICE_H
int rev3_capture_available(void);
int rev3_capture_start(void);
void rev3_camera_poll(void);
#endif
