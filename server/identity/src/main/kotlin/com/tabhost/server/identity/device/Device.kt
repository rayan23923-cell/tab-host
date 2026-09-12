package com.tabhost.server.identity.device

/** Minimal device registration needed for auth (one row per logged-in device/session).
 * The fuller device-management module (status, live "last seen" heartbeat feed, ...)
 * extends this same table rather than replacing it. */
enum class DeviceType { ANDROID_POS, ANDROID_PHONE, IPHONE, TABLET, WEB }

data class Device(
    val id: String,
    val userId: String,
    val deviceType: DeviceType,
    val deviceName: String,
    val appVersion: String,
    val osVersion: String,
    val lastSeenAt: String,
    val createdAt: String,
)
