package com.tabhost.client.discovery

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import com.tabhost.shared.protocol.ApiRoutes
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.callbackFlow

data class DiscoveredHost(val name: String, val address: String, val port: Int)

/** Browses the LAN for the tablet host's advertised `_tabhost._tcp` service. */
class NsdDiscovery(private val context: Context) {

    fun discover(): Flow<List<DiscoveredHost>> = callbackFlow {
        val nsdManager = context.applicationContext.getSystemService(Context.NSD_SERVICE) as NsdManager
        val found = linkedMapOf<String, DiscoveredHost>()

        fun emitCurrent() {
            trySend(found.values.toList())
        }

        val resolveListener = { service: NsdServiceInfo ->
            object : NsdManager.ResolveListener {
                override fun onResolveFailed(serviceInfo: NsdServiceInfo, errorCode: Int) {}
                override fun onServiceResolved(serviceInfo: NsdServiceInfo) {
                    val address = serviceInfo.host?.hostAddress ?: return
                    found[serviceInfo.serviceName] = DiscoveredHost(serviceInfo.serviceName, address, serviceInfo.port)
                    emitCurrent()
                }
            }
        }

        val discoveryListener = object : NsdManager.DiscoveryListener {
            override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) {}
            override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) {}
            override fun onDiscoveryStarted(serviceType: String) {}
            override fun onDiscoveryStopped(serviceType: String) {}

            override fun onServiceFound(service: NsdServiceInfo) {
                nsdManager.resolveService(service, resolveListener(service))
            }

            override fun onServiceLost(service: NsdServiceInfo) {
                found.remove(service.serviceName)
                emitCurrent()
            }
        }

        nsdManager.discoverServices("${ApiRoutes.SERVICE_TYPE}.", NsdManager.PROTOCOL_DNS_SD, discoveryListener)

        awaitClose { runCatching { nsdManager.stopServiceDiscovery(discoveryListener) } }
    }
}
