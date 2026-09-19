# anesok_camera

Native client for the ANESOK-401 WiFi dental camera (replaces the vendor app). Pure `dart:io`, no Flutter
imports, so it is unit tested against fake cameras (`test/anesok_camera/`).

* `camera_client.dart` — live video: one UDP command starts the stream, datagrams are reassembled into JPEG frames.
* `camera_control.dart` — device info and the light (read-back verified).
* `button_watcher.dart` — presses of the physical button on the camera.
* `wire.dart` — packet formats. `hex.dart` — helpers.

Copied from the ANESOK camera project (`D:\anesok\lib\protocol`); keep the two in sync if the protocol code changes.
Changing the camera's Wi-Fi name/password is deliberately not implemented (it happens over USB in the vendor's PC app).
