package com.clinichost.desktop

import com.clinicsystem.api.ServerHandle
import com.clinicsystem.api.control.ServerControlCenter
import com.clinicsystem.api.startServer
import com.clinicsystem.core.config.AppConfig
import com.clinicsystem.core.sms.NoOpSmsSender
import java.awt.CheckboxMenuItem
import java.awt.Color
import java.awt.Font
import java.awt.GraphicsEnvironment
import java.awt.GridLayout
import java.awt.Image
import java.awt.MenuItem
import java.awt.PopupMenu
import java.awt.SystemTray
import java.awt.Toolkit
import java.awt.TrayIcon
import java.awt.datatransfer.StringSelection
import java.awt.image.BufferedImage
import java.io.File
import java.util.concurrent.CountDownLatch
import javax.swing.JCheckBox
import javax.swing.JLabel
import javax.swing.JOptionPane
import javax.swing.JPanel
import javax.swing.JPasswordField
import javax.swing.JTextField
import javax.swing.SwingUtilities
import org.slf4j.LoggerFactory

// `by lazy` is load-bearing, not stylistic: a plain top-level `val` becomes a static field of
// this file's compiled MainKt class, initialized in <clinit> — which the JVM runs to completion
// before the static main() method body starts. That would call LoggerFactory.getLogger() (and
// so trigger logback's one-time static config read of LOG_DIR) before main() ever reaches its
// own System.setProperty("LOG_DIR", ...) call below, silently sending logs to the default
// "./logs" instead. Confirmed by actually running this: without `by lazy`, no log file was ever
// written. Deferring construction until first real use (inside main(), after that line runs)
// avoids the trap.
private val logger by lazy { LoggerFactory.getLogger("ClinicHostDesktop") }

/**
 * Plain-desktop equivalent of clinic-host's Android `ClinicHostForegroundService`: boots the
 * exact same clinic-system server, but on a machine (Windows, in practice — this is pure JVM so
 * it also runs on Linux/macOS) that already has a full, unmodified JDK, so none of Android's
 * workarounds apply. Notably: the default `org.sqlite.JDBC` driver and HikariCP pooling both
 * work as-is here (see `AppConfig`'s docs on why Android needed to override them) — there is
 * nothing to patch for this platform.
 */
fun main() {
    // CLINIC_HOST_HOME / CLINIC_HOST_MANAGED are set by the Windows control panel
    // (clinic-host-windows/panel), which owns the window, tray icon, start-with-Windows and
    // backups itself and runs this process with no UI of its own. See [ManagedMode].
    val baseDir = System.getenv("CLINIC_HOST_HOME")?.takeIf { it.isNotBlank() }?.let(::File)
        ?: File(System.getProperty("user.home"), ".clinic-host")
    baseDir.mkdirs()
    val managed = System.getenv("CLINIC_HOST_MANAGED") == "1"

    // Captured before DesktopSettingsStore/AppConfig.load ever touch config.properties (loading
    // AppConfig immediately generates and persists jwtSecret/adminPassword into it) — this is the
    // only point where "has this app ever run on this machine before" can still be answered.
    val isFirstRun = !File(baseDir, "config.properties").exists()

    // Must be set before AppConfig.load()/startServer() ever touches Application.kt's top-level
    // `logger` property, which triggers logback's one-time static init reading LOG_DIR — the
    // default "./logs" resolves relative to a working directory a double-clicked exe/shortcut
    // may not control, same ordering requirement clinic-host's Android service documents.
    System.setProperty("LOG_DIR", File(baseDir, "logs").absolutePath)

    val settings = DesktopSettingsStore(baseDir)

    val config = AppConfig.load { key ->
        // In managed mode the panel passes its own settings (ports, HTTPS, host name) as
        // environment variables; they win over this store's values.
        (if (managed) System.getenv(key)?.takeIf { it.isNotBlank() } else null) ?: when (key) {
            "SERVER_PORT" -> settings.port.toString()
            "DATABASE_PATH" -> File(baseDir, "clinicsystem.db").absolutePath
            "UPLOADS_PATH" -> File(baseDir, "uploads").absolutePath
            "JWT_SECRET" -> settings.jwtSecret
            "ADMIN_BOOTSTRAP_EMAIL" -> settings.adminEmail
            "ADMIN_BOOTSTRAP_PASSWORD" -> settings.adminPassword
            // Deliberately not "production": that mode is for an internet-facing deployment
            // behind its own TLS/reverse-proxy story (see clinic-system/README.md), out of scope
            // for a LAN-only clinic station — same reasoning clinic-host uses on Android. The
            // secrets above are still real, per-install generated values, never the well-known
            // development defaults.
            "ENVIRONMENT" -> "development"
            "AI_ENABLED" -> settings.aiEnabled.toString()
            "ANTHROPIC_API_KEY" -> settings.anthropicApiKey
            "AI_MOCK_MODE" -> settings.aiMockMode.toString()
            "TLS_DIR" -> File(baseDir, "tls").absolutePath
            else -> null
        }
    }

    // The /server-admin page changes the Windows panel's settings (only when the panel runs this server).
    if (managed) ServerControlCenter.host = PanelHostControl(baseDir)

    val handle: ServerHandle
    try {
        // A typical Windows PC has no SIM/cellular radio, so this always answers "unavailable"
        // in practice — same graceful degrade every other clinic-host install without a SIM
        // already gets (see SmsSender's doc comment). Wiring a real sender here would need a
        // USB/Bluetooth GSM modem driven over AT commands, which is a distinct feature nobody
        // has asked for on this platform.
        handle = startServer(config, smsSender = NoOpSmsSender, printerTransports = desktopPrinterTransports(), pdfRasterizer = PdfBoxRasterizer())
    } catch (e: Exception) {
        logger.error("Failed to start server", e)
        if (!GraphicsEnvironment.isHeadless()) {
            JOptionPane.showMessageDialog(null, "Failed to start the clinic server:\n${e.message}", "Clinic Host", JOptionPane.ERROR_MESSAGE)
        }
        return
    }

    DiscoveryResponder.start(config.serverPort)
    // With local HTTPS on, the server itself already answers its own `.local` name
    // (azo-clinic.local, see OfflineHttps), so a second responder is not started.
    if (!config.localHttpsEnabled) {
        NetworkUtils.currentLanAddresses().firstOrNull()?.let { MdnsAdvertiser.start(it, config.serverPort) }
    }

    if (managed) {
        ManagedMode.run(baseDir, File(baseDir, "clinicsystem.db"), handle) {
            MdnsAdvertiser.stop()
            DiscoveryResponder.stop()
        }
        return
    }

    // Applied on every launch, not just the first: a fresh install has no config.properties yet,
    // so DesktopSettingsStore.autoStartOnBoot's default of true takes effect right here, with no
    // extra step for whoever set the PC up. Re-checking isEnabled() each time also makes this
    // self-healing if the Startup-folder launcher was ever deleted externally while the
    // preference itself stayed true (e.g. a Windows profile reset).
    if (StartupManager.isSupported() && settings.autoStartOnBoot && !StartupManager.isEnabled()) {
        StartupManager.setEnabled(true)
    }

    // Offered once, on the very first launch on this machine — not repeated on every startup,
    // and never run without this explicit yes: installing third-party software isn't something
    // to do silently, and Windows will show its own UAC prompt for the actual install regardless.
    if (isFirstRun && !GraphicsEnvironment.isHeadless() && !TailscaleManager.currentStatus().installed) {
        val choice = JOptionPane.showConfirmDialog(
            null,
            "This clinic server can also install Tailscale, so authorized staff can reach it " +
                "securely from outside this Wi-Fi network. Install it now?\n\n" +
                "(You can do this later too, from the tray icon's menu.)",
            "Clinic Host — Remote Access",
            JOptionPane.YES_NO_OPTION,
        )
        if (choice == JOptionPane.YES_OPTION) {
            runTailscaleInstallFlow(settings)
        }
    }

    val shutdownLatch = CountDownLatch(1)
    Runtime.getRuntime().addShutdownHook(
        Thread {
            logger.info("Shutdown signal received, stopping gracefully")
            MdnsAdvertiser.stop()
            DiscoveryResponder.stop()
            handle.stop()
            shutdownLatch.countDown()
        },
    )

    if (SystemTray.isSupported() && !GraphicsEnvironment.isHeadless()) {
        runTrayUi(settings, config, shutdownLatch)
    } else {
        // No desktop session available (e.g. launched under a service wrapper or over SSH) —
        // fall back to exactly the behavior of clinic-system's own plain-JVM `main()`. The log
        // line is this mode's only "dashboard".
        logger.info(
            "No system tray available; running headless on port {} (also reachable at http://{}:{})",
            config.serverPort,
            MdnsAdvertiser.hostname,
            config.serverPort,
        )
        logger.info("Tailscale: {}", tailscaleStatusText(TailscaleManager.currentStatus(), config.serverPort))
        shutdownLatch.await()
    }
}

private fun runTrayUi(settings: DesktopSettingsStore, config: AppConfig, shutdownLatch: CountDownLatch) {
    val tray = SystemTray.getSystemTray()
    val icon = TrayIcon(createTrayImage(), "Clinic Host")
    icon.isImageAutoSize = true

    val addresses = NetworkUtils.currentLanAddresses()
    val addressLabel = if (addresses.isNotEmpty()) "${addresses.first()}:${config.serverPort}" else "port ${config.serverPort}"

    val popup = PopupMenu()
    popup.add(MenuItem("Clinic Host — running on $addressLabel").apply { isEnabled = false })
    // The fixed mDNS name — unlike addressLabel above, this keeps working after a DHCP lease
    // changes this PC's IP, so it's worth showing alongside the current address, not instead of
    // it (mDNS resolution isn't guaranteed on every LAN — see MdnsAdvertiser's doc comment).
    popup.add(MenuItem("Static address: http://${MdnsAdvertiser.hostname}:${config.serverPort}").apply { isEnabled = false })
    val tailscale = TailscaleManager.currentStatus()
    popup.add(MenuItem(tailscaleStatusText(tailscale, config.serverPort)).apply { isEnabled = false })
    if (!tailscale.connected) {
        // Same flow whether Tailscale needs installing or just connecting — installAndConfigure()
        // already skips the MSI step when it finds Tailscale installed (see its own doc comment).
        popup.add(
            MenuItem(if (tailscale.installed) "Connect Tailscale..." else "Install & Configure Tailscale...").apply {
                addActionListener { runTailscaleInstallFlow(settings) }
            },
        )
    }
    popup.addSeparator()
    popup.add(
        MenuItem("Copy admin login").apply {
            addActionListener {
                val text = "${settings.adminEmail} / ${settings.adminPassword}"
                Toolkit.getDefaultToolkit().systemClipboard.setContents(StringSelection(text), null)
                icon.displayMessage("Clinic Host", "Admin login copied to clipboard", TrayIcon.MessageType.INFO)
            }
        },
    )
    popup.add(
        MenuItem("Settings...").apply {
            addActionListener { showSettingsDialog(settings) }
        },
    )
    if (StartupManager.isSupported()) {
        popup.add(
            // Reflects settings.autoStartOnBoot (the persisted preference, defaulted to true and
            // already applied by main() above), not just the Startup folder's current filesystem
            // state — toggling it here updates both, keeping them in sync.
            CheckboxMenuItem("Start with Windows", settings.autoStartOnBoot).apply {
                addItemListener {
                    settings.autoStartOnBoot = state
                    StartupManager.setEnabled(state)
                }
            },
        )
    }
    popup.add(
        MenuItem("Exit").apply {
            // Runtime.exit() runs the shutdown hook registered in main() before the process
            // actually terminates, so the server/discovery responder still stop cleanly.
            addActionListener { Runtime.getRuntime().exit(0) }
        },
    )

    icon.popupMenu = popup
    icon.addActionListener { showSettingsDialog(settings) } // double-click opens settings
    tray.add(icon)
    icon.displayMessage("Clinic Host", "Server started on $addressLabel", TrayIcon.MessageType.INFO)

    shutdownLatch.await()
}

private fun showSettingsDialog(settings: DesktopSettingsStore) {
    val panel = JPanel(GridLayout(0, 2, 8, 8))
    val portField = JTextField(settings.port.toString())
    val emailField = JTextField(settings.adminEmail)
    val aiCheckbox = JCheckBox("Enable AI features", settings.aiEnabled)
    val apiKeyField = JPasswordField(settings.anthropicApiKey ?: "")
    val tailscaleKeyField = JPasswordField(settings.tailscaleAuthKey ?: "")

    panel.add(JLabel("Port (restart required):"))
    panel.add(portField)
    panel.add(JLabel("Admin email:"))
    panel.add(emailField)
    panel.add(JLabel("Admin password:"))
    panel.add(JLabel(settings.adminPassword))
    panel.add(aiCheckbox)
    panel.add(JLabel())
    panel.add(JLabel("Anthropic API key:"))
    panel.add(apiKeyField)
    panel.add(JLabel("Tailscale auth key (optional):"))
    panel.add(tailscaleKeyField)

    val result = JOptionPane.showConfirmDialog(null, panel, "Clinic Host Settings", JOptionPane.OK_CANCEL_OPTION)
    if (result != JOptionPane.OK_OPTION) return

    portField.text.toIntOrNull()?.let { settings.port = it }
    settings.adminEmail = emailField.text
    settings.aiEnabled = aiCheckbox.isSelected
    settings.anthropicApiKey = String(apiKeyField.password)
    settings.tailscaleAuthKey = String(tailscaleKeyField.password)
    JOptionPane.showMessageDialog(null, "Settings saved. Restart Clinic Host for the port or AI changes to take effect.")
}

/** Confirms with whoever is at the machine before doing anything (see [TailscaleInstaller]'s own
 * doc comment for why), then runs the actual install/connect off the UI thread — it can take
 * minutes — and reports the outcome once it's done. Shared by the first-run offer in [main] and
 * the tray menu's "Install & Configure Tailscale.../Connect Tailscale..." action. */
private fun runTailscaleInstallFlow(settings: DesktopSettingsStore) {
    val hasAuthKey = settings.tailscaleAuthKey != null
    val confirmed = JOptionPane.showConfirmDialog(
        null,
        "This will download and install Tailscale from tailscale.com" +
            (if (hasAuthKey) ", then connect it using the auth key saved in Settings." else ".") +
            "\n\nWindows will ask you to approve the installation. Continue?",
        "Install Tailscale",
        JOptionPane.YES_NO_OPTION,
    )
    if (confirmed != JOptionPane.YES_OPTION) return

    Thread {
        val result = TailscaleInstaller.installAndConfigure(settings.tailscaleAuthKey, hostname = null)
        SwingUtilities.invokeLater {
            when (result) {
                is TailscaleInstaller.Result.Success -> JOptionPane.showMessageDialog(null, result.message, "Clinic Host", JOptionPane.INFORMATION_MESSAGE)
                is TailscaleInstaller.Result.Failed -> {
                    JOptionPane.showMessageDialog(
                        null,
                        "Could not finish setting up Tailscale: ${result.reason}\n\nOpening the manual download page instead.",
                        "Clinic Host",
                        JOptionPane.WARNING_MESSAGE,
                    )
                    TailscaleManager.openDownloadPage()
                }
            }
        }
    }.start()
}

/** Shared between the tray menu item and the headless-mode log line, so both surfaces describe
 * Tailscale the same way — see [TailscaleManager]'s own doc comment for why this needs nothing
 * like clinic-host's Android accessibility-service workaround. Three real states, not two:
 * confirmed by running this that collapsing "not installed" into the same branch as "installed
 * but not connected" silently mislabels a machine with no Tailscale at all. */
private fun tailscaleStatusText(status: TailscaleManager.Status, serverPort: Int): String =
    when {
        status.connected -> "Remote access (Tailscale): http://${status.tailscaleIp}:$serverPort"
        status.installed -> "Tailscale is installed but not connected — open it to sign in/reconnect"
        else -> "Tailscale is not installed"
    }

private fun createTrayImage(): Image {
    val size = 16
    val img = BufferedImage(size, size, BufferedImage.TYPE_INT_ARGB)
    val g = img.createGraphics()
    g.color = Color(0x15, 0x65, 0xC0)
    g.fillOval(0, 0, size, size)
    g.color = Color.WHITE
    g.font = Font("SansSerif", Font.BOLD, 11)
    g.drawString("C", 5, 12)
    g.dispose()
    return img
}
