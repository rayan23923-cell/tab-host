package com.tabhost.host.discovery

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.util.Log
import com.tabhost.shared.protocol.ApiRoutes

/** Advertises this tablet as a `_tabhost._tcp` service so client/TV apps can find it on the LAN. */
class NsdAdvertiser(context: Context) {
    private val nsdManager = context.applicationContext.getSystemService(Context.NSD_SERVICE) as NsdManager
    private var registered = false

    private val listener = object : NsdManager.RegistrationListener {
        override fun onServiceRegistered(info: NsdServiceInfo) {
            registered = true
            Log.i(TAG, "Registered as ${info.serviceName}")
        }

        override fun onRegistrationFailed(info: NsdServiceInfo, errorCode: Int) {
            Log.e(TAG, "Registration failed: $errorCode")
        }

        override fun onServiceUnregistered(info: NsdServiceInfo) {
            registered = false
        }

        override fun onUnregistrationFailed(info: NsdServiceInfo, errorCode: Int) {
            Log.e(TAG, "Unregistration failed: $errorCode")
        }
    }

    fun start(deviceName: String, port: Int = ApiRoutes.DEFAULT_PORT) {
        if (registered) return
        val serviceInfo = NsdServiceInfo().apply {
            serviceName = deviceName
            serviceType = "${ApiRoutes.SERVICE_TYPE}."
            setPort(port)
        }
        nsdManager.registerService(serviceInfo, NsdManager.PROTOCOL_DNS_SD, listener)
    }

    fun stop() {
        if (!registered) return
        runCatching { nsdManager.unregisterService(listener) }
    }

    companion object {
        private const val TAG = "NsdAdvertiser"
    }
}
