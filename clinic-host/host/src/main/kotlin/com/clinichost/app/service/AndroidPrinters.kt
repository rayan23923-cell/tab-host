package com.clinichost.app.service

import android.Manifest
import android.annotation.SuppressLint
import android.app.PendingIntent
import android.bluetooth.BluetoothClass
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.usb.UsbConstants
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbEndpoint
import android.hardware.usb.UsbInterface
import android.hardware.usb.UsbManager
import android.os.Build
import com.clinicsystem.core.printing.DiscoveredPrinter
import com.clinicsystem.core.printing.PrinterTransport
import java.util.UUID

/** Bluetooth and USB printing for the server when it runs on an Android device. */
fun androidPrinterTransports(context: Context): List<PrinterTransport> =
    listOf(BluetoothPrinterTransport(context.applicationContext), UsbPrinterTransport(context.applicationContext))

/**
 * Receipt printers paired with this device over classic Bluetooth (the SPP profile nearly every
 * Bluetooth receipt printer speaks). Pairing happens once in Android's Bluetooth settings.
 */
class BluetoothPrinterTransport(private val context: Context) : PrinterTransport {
    override val kind = "bluetooth"
    override val labelAr = "طابعة بلوتوث مقترنة بجهاز السيرفر"
    override val labelEn = "Bluetooth printer paired with the server device"

    private val adapter get() = (context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)?.adapter

    fun hasPermission(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
            context.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED

    @SuppressLint("MissingPermission")
    override fun discover(): List<DiscoveredPrinter> {
        if (!hasPermission()) throw IllegalStateException("امنح إذن البلوتوث لتطبيق Clinic Host أولاً")
        val a = adapter ?: return emptyList()
        if (!a.isEnabled) throw IllegalStateException("البلوتوث مطفأ على جهاز السيرفر")
        return a.bondedDevices.orEmpty()
            .sortedByDescending { it.bluetoothClass?.majorDeviceClass == BluetoothClass.Device.Major.IMAGING }
            .map { d ->
                val isPrinter = d.bluetoothClass?.majorDeviceClass == BluetoothClass.Device.Major.IMAGING
                DiscoveredPrinter(kind, d.address, d.name ?: d.address, if (isPrinter) "طابعة مقترنة" else "جهاز مقترن")
            }
    }

    @SuppressLint("MissingPermission")
    override fun sendRaw(address: String, bytes: ByteArray) {
        if (!hasPermission()) throw IllegalStateException("امنح إذن البلوتوث لتطبيق Clinic Host أولاً")
        val a = adapter ?: throw IllegalStateException("لا يوجد بلوتوث في جهاز السيرفر")
        if (!a.isEnabled) throw IllegalStateException("البلوتوث مطفأ على جهاز السيرفر")
        val device = a.getRemoteDevice(address.trim().uppercase())
        runCatching { a.cancelDiscovery() }
        val socket = connect(device)
        try {
            val out = socket.outputStream
            var i = 0
            while (i < bytes.size) {
                val n = minOf(1024, bytes.size - i)
                out.write(bytes, i, n)
                out.flush()
                i += n
                Thread.sleep(20)
            }
            // Closing at once can cut off the end of the receipt on cheap printers.
            Thread.sleep(600)
        } finally {
            runCatching { socket.close() }
        }
    }

    @SuppressLint("MissingPermission")
    private fun connect(device: BluetoothDevice): BluetoothSocket {
        val first = runCatching {
            device.createRfcommSocketToServiceRecord(SPP).also { it.connect() }
        }
        first.getOrNull()?.let { return it }
        // Some printers don't publish SPP in their SDP record; channel 1 is what they use.
        return runCatching {
            val m = device.javaClass.getMethod("createRfcommSocket", Int::class.javaPrimitiveType)
            (m.invoke(device, 1) as BluetoothSocket).also { it.connect() }
        }.getOrElse {
            throw IllegalStateException("تعذر الاتصال بالطابعة ${device.name ?: device.address} — تأكد أنها مشغلة وقريبة (${first.exceptionOrNull()?.message})")
        }
    }

    companion object {
        private val SPP: UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")
    }
}

/** Receipt printers plugged into the server device's USB port (with an OTG cable on a phone/tablet). */
class UsbPrinterTransport(private val context: Context) : PrinterTransport {
    override val kind = "usb"
    override val labelAr = "طابعة USB موصولة بجهاز السيرفر"
    override val labelEn = "USB printer plugged into the server device"

    private val usb get() = context.getSystemService(Context.USB_SERVICE) as UsbManager

    override fun discover(): List<DiscoveredPrinter> =
        usb.deviceList.values.filter { outEndpoint(it) != null }.map { d ->
            val name = listOfNotNull(d.manufacturerNameOrNull(), d.productNameOrNull()).joinToString(" ").ifBlank { "USB ${d.vendorId}:${d.productId}" }
            val isPrinter = (0 until d.interfaceCount).any { d.getInterface(it).interfaceClass == UsbConstants.USB_CLASS_PRINTER }
            DiscoveredPrinter(kind, address(d), name, if (isPrinter) "طابعة USB" else "جهاز USB")
        }

    override fun sendRaw(address: String, bytes: ByteArray) {
        val device = usb.deviceList.values.firstOrNull { address(it).equals(address.trim(), ignoreCase = true) }
            ?: throw IllegalStateException("طابعة USB غير موصولة بجهاز السيرفر")
        if (!usb.hasPermission(device)) {
            requestPermission(device)
            throw IllegalStateException("اقبل إذن الوصول إلى طابعة USB على شاشة جهاز السيرفر ثم أعد الطباعة")
        }
        val (intf, ep) = outEndpoint(device) ?: throw IllegalStateException("هذا الجهاز ليس طابعة")
        val conn = usb.openDevice(device) ?: throw IllegalStateException("تعذر فتح طابعة USB")
        try {
            if (!conn.claimInterface(intf, true)) throw IllegalStateException("طابعة USB مشغولة")
            var i = 0
            while (i < bytes.size) {
                val n = minOf(ep.maxPacketSize.coerceAtLeast(64) * 16, bytes.size - i)
                val chunk = bytes.copyOfRange(i, i + n)
                val sent = conn.bulkTransfer(ep, chunk, n, 5_000)
                if (sent < 0) throw IllegalStateException("انقطع الاتصال بطابعة USB")
                i += sent.coerceAtLeast(1)
            }
            conn.releaseInterface(intf)
        } finally {
            conn.close()
        }
    }

    fun requestPermission(device: UsbDevice) {
        val intent = Intent(ACTION_USB_PERMISSION).setPackage(context.packageName)
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0
        usb.requestPermission(device, PendingIntent.getBroadcast(context, 0, intent, flags))
    }

    /** Asks for access to every printer-like USB device that doesn't have it yet (from the host screen). */
    fun requestMissingPermissions() {
        usb.deviceList.values.filter { outEndpoint(it) != null && !usb.hasPermission(it) }.forEach { requestPermission(it) }
    }

    private fun outEndpoint(d: UsbDevice): Pair<UsbInterface, UsbEndpoint>? {
        val interfaces = (0 until d.interfaceCount).map { d.getInterface(it) }
            .sortedByDescending { it.interfaceClass == UsbConstants.USB_CLASS_PRINTER }
        for (intf in interfaces) {
            for (e in 0 until intf.endpointCount) {
                val ep = intf.getEndpoint(e)
                if (ep.type == UsbConstants.USB_ENDPOINT_XFER_BULK && ep.direction == UsbConstants.USB_DIR_OUT) return intf to ep
            }
        }
        return null
    }

    private fun address(d: UsbDevice) = "%04x:%04x".format(d.vendorId, d.productId)

    private fun UsbDevice.manufacturerNameOrNull() = runCatching { manufacturerName }.getOrNull()
    private fun UsbDevice.productNameOrNull() = runCatching { productName }.getOrNull()

    companion object {
        const val ACTION_USB_PERMISSION = "com.clinichost.app.USB_PRINTER_PERMISSION"
    }
}

/** Draws receipt-sized PDFs for receipt printers with Android's own PdfRenderer. */
class AndroidPdfRasterizer(private val context: Context) : com.clinicsystem.core.printing.PdfRasterizer {
    override fun render(pdf: ByteArray, widthPx: Int): List<com.clinicsystem.core.printing.MonoImage> {
        val file = java.io.File.createTempFile("print", ".pdf", context.cacheDir)
        try {
            file.writeBytes(pdf)
            android.os.ParcelFileDescriptor.open(file, android.os.ParcelFileDescriptor.MODE_READ_ONLY).use { fd ->
                val renderer = android.graphics.pdf.PdfRenderer(fd)
                try {
                    return (0 until renderer.pageCount).map { i ->
                        renderer.openPage(i).use { page ->
                            val height = (page.height.toDouble() * widthPx / page.width).toInt().coerceAtLeast(1)
                            val bmp = android.graphics.Bitmap.createBitmap(widthPx, height, android.graphics.Bitmap.Config.ARGB_8888)
                            bmp.eraseColor(android.graphics.Color.WHITE)
                            page.render(bmp, null, null, android.graphics.pdf.PdfRenderer.Page.RENDER_MODE_FOR_PRINT)
                            val px = IntArray(widthPx * height)
                            bmp.getPixels(px, 0, widthPx, 0, 0, widthPx, height)
                            bmp.recycle()
                            com.clinicsystem.core.printing.MonoImage.fromGrey(widthPx, height, { x, y ->
                                val c = px[y * widthPx + x]
                                (((c shr 16) and 0xff) * 30 + ((c shr 8) and 0xff) * 59 + (c and 0xff) * 11) / 100
                            })
                        }
                    }
                } finally {
                    renderer.close()
                }
            }
        } finally {
            file.delete()
        }
    }
}
