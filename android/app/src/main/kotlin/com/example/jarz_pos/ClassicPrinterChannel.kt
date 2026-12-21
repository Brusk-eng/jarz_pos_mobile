package com.example.jarz_pos

import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothSocket
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.io.OutputStream
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.locks.ReentrantLock
import kotlin.concurrent.withLock

class ClassicPrinterChannel : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private val adapter: BluetoothAdapter? get() = BluetoothAdapter.getDefaultAdapter()

    // SPP UUID
    private val sppUUID: UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")
    private val mainHandler = Handler(Looper.getMainLooper())
    private val ioExecutor = Executors.newSingleThreadExecutor()

    private var socket: BluetoothSocket? = null
    private var out: OutputStream? = null
    @Volatile private var connectedMac: String? = null
    @Volatile private var connectedAtMs: Long = 0L
    private val lock = ReentrantLock()
    private var appContext: Context? = null

    // A printer that is switched off never fails a socket call by itself: the
    // socket stays "connected" until the next write throws. The system does
    // announce the dropped link, so listen for it and tell Dart at once.
    private val aclReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action != BluetoothDevice.ACTION_ACL_DISCONNECTED) return
            @Suppress("DEPRECATION")
            val dev: BluetoothDevice? = intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE)
            val mac = dev?.address ?: return
            if (!mac.equals(connectedMac, ignoreCase = true)) return
            // A late broadcast for the link we just replaced must not kill the
            // fresh socket that reconnect opened to the same printer.
            if (System.currentTimeMillis() - connectedAtMs < 1500) return
            ioExecutor.execute {
                disconnectInternal()
                mainHandler.post {
                    try { channel.invokeMethod("onDisconnected", mapOf("mac" to mac)) } catch (_: Exception) {}
                }
            }
        }
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel = MethodChannel(binding.binaryMessenger, "classic_printer")
        channel.setMethodCallHandler(this)
        appContext = binding.applicationContext
        try {
            val filter = IntentFilter(BluetoothDevice.ACTION_ACL_DISCONNECTED)
            if (Build.VERSION.SDK_INT >= 33) {
                binding.applicationContext.registerReceiver(aclReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                binding.applicationContext.registerReceiver(aclReceiver, filter)
            }
        } catch (e: Exception) {
            Log.w("ClassicPrinter", "ACL receiver not registered", e)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        try { appContext?.unregisterReceiver(aclReceiver) } catch (_: Exception) {}
        appContext = null
        disconnectInternal()
        ioExecutor.shutdownNow()
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getBondedDevices" -> {
                val bonded = adapter?.bondedDevices?.map { d -> mapOf("name" to (d.name ?: ""), "mac" to d.address) } ?: emptyList()
                result.success(bonded)
            }
            "connect" -> {
                val mac = call.argument<String>("mac")
                if (mac.isNullOrEmpty()) { result.success(false); return }
                // RFCOMM connect blocks for seconds (longer when the printer is
                // off), so it must not run on the platform thread.
                ioExecutor.execute {
                    val ok = connectInternal(mac)
                    mainHandler.post { result.success(ok) }
                }
            }
            "disconnect" -> {
                ioExecutor.execute {
                    disconnectInternal()
                    mainHandler.post { result.success(null) }
                }
            }
            "write" -> {
                val data = call.argument<ByteArray>("data")
                if (data == null) { result.success(false); return }
                val ok = writeInternal(data)
                result.success(ok)
            }
            "writeJob" -> {
                val data = call.argument<ByteArray>("data")
                if (data == null) { result.success(false); return }
                val chunkSize = call.argument<Int>("chunkSize") ?: 192
                val chunkDelayMs = call.argument<Int>("chunkDelayMs") ?: 18
                val tailDelayMs = call.argument<Int>("tailDelayMs") ?: 1200

                ioExecutor.execute {
                    val ok = writeJobInternal(data, chunkSize, chunkDelayMs, tailDelayMs)
                    mainHandler.post { result.success(ok) }
                }
            }
            "isConnected" -> result.success(socket?.isConnected == true && out != null)
            else -> result.notImplemented()
        }
    }

    private fun connectInternal(mac: String): Boolean {
        lock.withLock {
            val hadSocket = socket != null
            disconnectInternal()
            val a = adapter ?: return false
            if (!a.isEnabled) return false
            val dev: BluetoothDevice = (try { a.getRemoteDevice(mac) } catch (e: IllegalArgumentException) { null }) ?: return false
            // An inquiry scan running in the background makes RFCOMM connects fail.
            try { a.cancelDiscovery() } catch (_: SecurityException) {}
            // Closing an RFCOMM socket and opening a new one to the same printer
            // straight away fails ("read failed, socket might closed"): give the
            // stack a moment to release the old channel.
            if (hadSocket) sleepQuietly(400)

            // Printers differ in which socket they accept, and a printer that has
            // just been switched back on often refuses the first try. Walk the
            // known socket kinds, twice, before giving up.
            val factories: List<(BluetoothDevice) -> BluetoothSocket> = listOf(
                { d -> d.createInsecureRfcommSocketToServiceRecord(sppUUID) },
                { d -> d.createRfcommSocketToServiceRecord(sppUUID) },
                { d ->
                    val m = d.javaClass.getMethod("createRfcommSocket", Int::class.javaPrimitiveType)
                    m.invoke(d, 1) as BluetoothSocket
                },
            )
            // A printer that is off costs ~5 s per attempt (page timeout), so
            // stop trying once the budget is spent; Dart retries later.
            val deadline = System.currentTimeMillis() + 15_000
            for (round in 0 until 2) {
                if (round > 0) sleepQuietly(800)
                for (factory in factories) {
                    if (System.currentTimeMillis() > deadline) break
                    var s: BluetoothSocket? = null
                    try {
                        s = factory(dev)
                        s.connect()
                        socket = s
                        out = s.outputStream
                        connectedMac = mac
                        connectedAtMs = System.currentTimeMillis()
                        return true
                    } catch (e: Exception) {
                        Log.w("ClassicPrinter", "connect attempt failed (round $round)", e)
                        try { s?.close() } catch (_: Exception) {}
                        sleepQuietly(250)
                    }
                }
            }
            disconnectInternal()
            return false
        }
    }

    private fun sleepQuietly(ms: Long) {
        try { Thread.sleep(ms) } catch (_: InterruptedException) {}
    }

    private fun writeInternal(data: ByteArray): Boolean {
        lock.withLock {
            val o = out ?: return false
            return try {
                o.write(data)
                o.flush()
                true
            } catch (e: IOException) {
                Log.e("ClassicPrinter", "write error", e)
                disconnectInternal()
                false
            }
        }
    }

    private fun writeJobInternal(
        data: ByteArray,
        chunkSize: Int,
        chunkDelayMs: Int,
        tailDelayMs: Int,
    ): Boolean {
        lock.withLock {
            val o = out ?: return false
            val safeChunkSize = chunkSize.coerceIn(64, 2048)
            val safeChunkDelay = chunkDelayMs.coerceIn(0, 1000).toLong()
            val safeTailDelay = tailDelayMs.coerceIn(0, 5000).toLong()

            return try {
                var offset = 0
                while (offset < data.size) {
                    val length = minOf(safeChunkSize, data.size - offset)
                    o.write(data, offset, length)
                    offset += length
                    if (safeChunkDelay > 0 && offset < data.size) {
                        Thread.sleep(safeChunkDelay)
                    }
                }
                o.flush()
                if (safeTailDelay > 0) {
                    Thread.sleep(safeTailDelay)
                }
                true
            } catch (e: Exception) {
                Log.e("ClassicPrinter", "write job error", e)
                disconnectInternal()
                false
            }
        }
    }

    private fun disconnectInternal() {
        lock.withLock {
            try { out?.flush() } catch (_: Exception) {}
            try { out?.close() } catch (_: Exception) {}
            try { socket?.close() } catch (_: Exception) {}
            out = null
            socket = null
            connectedMac = null
        }
    }
}
