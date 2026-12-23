import AppKit

/// Processo auxiliar que devolve as teclas ao macOS, libera o microfone e acerta a luz do teclado se o app travar ou for encerrado à força.
enum KeyGuard {
    private static var pid: pid_t = 0

    static func start() {
        guard pid == 0, let path = Bundle.main.executablePath else { return }
        var attr: posix_spawnattr_t?
        posix_spawnattr_init(&attr)
        defer { posix_spawnattr_destroy(&attr) }
        // Sessão própria: o macOS encerra o grupo de processos do app junto com ele.
        posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT))
        var argv: [UnsafeMutablePointer<CChar>?] = [path, "--guard", String(getpid())].map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) } }
        if posix_spawn(&pid, path, nil, &attr, &argv, environ) != 0 { pid = 0 }
    }

    /// No encerramento normal o próprio app já devolveu as teclas.
    static func stop() {
        if pid > 0 { kill(pid, SIGKILL) }
        pid = 0
    }

    static func run(watching parent: pid_t) -> Never {
        for sig in [SIGTERM, SIGINT, SIGHUP] { signal(sig, SIG_IGN) }
        func restore() -> Never {
            usleep(300_000)
            // Se o app já foi reaberto, as teclas são dele.
            let reopened = Bundle.main.bundleIdentifier.map { id in
                NSRunningApplication.runningApplications(withBundleIdentifier: id).contains { ![parent, getpid()].contains($0.processIdentifier) }
            } ?? false
            if !reopened { MediaKeys().setActive([]); Microphone.restore(); KeyboardLight.reset() }
            exit(0)
        }
        let src = DispatchSource.makeProcessSource(identifier: parent, eventMask: .exit, queue: .main)
        src.setEventHandler { restore() }
        src.resume()
        if kill(parent, 0) != 0 { restore() }
        withExtendedLifetime(src) { RunLoop.main.run() }
        exit(0)
    }
}
