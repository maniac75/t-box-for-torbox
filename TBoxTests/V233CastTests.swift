import XCTest

/// Lo que muestra T-Box cuando el Chromecast falla o se corta la conexión. Los mensajes del equipo se entregan a mano:
/// la conexión apunta a un puerto cerrado de este mismo equipo y nunca llega a establecerse.
@MainActor
final class CastFailureTests: XCTestCase {
    private var cast: CastManager!
    private let device = CastDevice(id: "ip:127.0.0.1", name: "Sala", endpoint: .hostPort(host: "127.0.0.1", port: 9))

    override func setUp() async throws {
        UserDefaults.standard.removeObject(forKey: "cast.session")
        cast = CastManager()
    }

    override func tearDown() async throws {
        cast.stop()
        cast.dismissFailure()
        cast = nil
        UserDefaults.standard.removeObject(forKey: "cast.session")
        UserDefaults.standard.removeObject(forKey: "cast.lastDevice")
    }

    private func receiver(_ json: String) {
        cast.handle(CastWire.Message(source: "receiver-0", destination: "sender-0",
                                     namespace: CastWire.Channel.receiver, payload: json))
    }

    private func media(_ status: String) {
        cast.handle(CastWire.Message(source: "web-1", destination: "sender-0", namespace: CastWire.Channel.media,
                                     payload: #"{"type":"MEDIA_STATUS","status":[\#(status)]}"#))
    }

    private func open(_ file: String = "video.mp4") {
        cast.cast(url: URL(string: "https://example.com/video")!, title: "Video", fileName: file, to: device)
        receiver(#"{"type":"RECEIVER_STATUS","status":{"applications":[{"appId":"CC1AD845","transportId":"web-1","sessionId":"s1"}]}}"#)
    }

    private func play(_ file: String = "video.mp4") {
        open(file)
        media(#"{"mediaSessionId":1,"playerState":"PLAYING","currentTime":30,"media":{"duration":600}}"#)
    }

    private var failure: String? {
        if case .failed(let text) = cast.phase { return text }
        return nil
    }

    // MARK: Error del equipo

    func testErrorWhilePlayingIsShown() {
        play()
        XCTAssertEqual(cast.phase, .playing)
        media(#"{"mediaSessionId":1,"playerState":"IDLE","idleReason":"ERROR"}"#)
        XCTAssertNotNil(failure)
        XCTAssertFalse(cast.isActive)
    }

    /// Si el equipo alcanzó a decir que cargaba pero nunca reprodujo, se prueba con el otro formato antes de avisar.
    func testErrorBeforeFirstFrameTriesTheNextType() {
        open("video.mkv")
        media(#"{"mediaSessionId":1,"playerState":"BUFFERING"}"#)
        cast.handle(CastWire.Message(source: "web-1", destination: "sender-0", namespace: CastWire.Channel.media,
                                     payload: #"{"type":"LOAD_FAILED"}"#))
        XCTAssertEqual(cast.phase, .loading)
        cast.handle(CastWire.Message(source: "web-1", destination: "sender-0", namespace: CastWire.Channel.media,
                                     payload: #"{"type":"LOAD_FAILED"}"#))
        XCTAssertNotNil(failure)
    }

    /// El equipo dice que no tiene nada: ya no se está reproduciendo.
    func testNothingPlayingClosesTheControls() {
        play()
        media("")
        XCTAssertEqual(cast.phase, .idle)
    }

    func testFinishedVideoStaysFinishedWhenTheDeviceIsEmpty() {
        play()
        media(#"{"mediaSessionId":1,"playerState":"IDLE","idleReason":"FINISHED"}"#)
        media("")
        XCTAssertEqual(cast.phase, .playing)
        XCTAssertTrue(cast.finished)
    }

    // MARK: Conexión cortada

    func testLostConnectionShowsReconnecting() {
        play()
        XCTAssertFalse(cast.reconnecting)
        cast.connectionLost()
        XCTAssertEqual(cast.phase, .playing)
        XCTAssertTrue(cast.reconnecting)
        // Sin conexión los controles no fingen que funcionan.
        cast.seek(to: 300)
        XCTAssertEqual(cast.position, 30)
        let volume = cast.volume
        cast.setVolume(volume == 0 ? 1 : 0)
        XCTAssertEqual(cast.volume, volume)
    }

    func testReconnectingEndsWhenTheDeviceAnswers() {
        play()
        cast.connectionLost()
        cast.resume()
        XCTAssertTrue(cast.reconnecting)
        receiver(#"{"type":"RECEIVER_STATUS","status":{"applications":[{"appId":"CC1AD845","transportId":"web-1","sessionId":"s1"}]}}"#)
        media(#"{"mediaSessionId":1,"playerState":"PLAYING","currentTime":45,"media":{"duration":600}}"#)
        XCTAssertFalse(cast.reconnecting)
        XCTAssertEqual(cast.position, 45)
    }

    /// El video terminó mientras no había conexión: no se queda «reconectando».
    func testVideoThatEndedWhileDisconnected() {
        play()
        cast.connectionLost()
        cast.resume()
        media(#"{"mediaSessionId":1,"playerState":"IDLE","idleReason":"FINISHED"}"#)
        XCTAssertFalse(cast.reconnecting)
        XCTAssertTrue(cast.finished)
    }

    func testGivesUpWithAMessageAndCanBeRetried() {
        play()
        for _ in CastManager.rejoinWaits {
            cast.connectionLost()
            XCTAssertTrue(cast.reconnecting)
        }
        cast.connectionLost()
        XCTAssertNotNil(failure)
        XCTAssertFalse(cast.reconnecting)
        XCTAssertTrue(cast.canRetry)
        cast.resume()
        XCTAssertEqual(cast.phase, .playing)
        XCTAssertTrue(cast.reconnecting)
    }

    /// Con la hoja cerrada, el ícono del televisor sigue en Biblioteca: es la única entrada a «Reintentar».
    func testGivingUpKeepsTheWayBackToTheControls() {
        play()
        for _ in 0...CastManager.rejoinWaits.count { cast.connectionLost() }
        XCTAssertNotNil(failure)
        XCTAssertTrue(cast.isActive)
        cast.sheetClosed()
        XCTAssertTrue(cast.canRetry)
        XCTAssertTrue(cast.isActive)
        // «Elegir otro equipo» sí lo descarta.
        cast.dismissFailure()
        XCTAssertFalse(cast.canRetry)
        XCTAssertFalse(cast.isActive)
    }

    /// «Desconectar» tras no poder detener: queda en reposo y el video se recuerda por si el equipo vuelve.
    func testDisconnectingLeavesNothingPending() {
        play()
        cast.connectionLost()
        XCTAssertFalse(cast.stop())
        cast.dismissFailure()
        XCTAssertEqual(cast.phase, .idle)
        XCTAssertFalse(cast.isActive)
        XCTAssertFalse(cast.reconnecting)
        cast.resume()
        XCTAssertEqual(cast.phase, .idle)
        XCTAssertNotNil(UserDefaults.standard.data(forKey: "cast.session"))
    }

    /// Un error que no es de conexión se olvida al cerrar la hoja, como siempre.
    func testClosingTheSheetForgetsOtherFailures() {
        play()
        media(#"{"mediaSessionId":1,"playerState":"IDLE","idleReason":"ERROR"}"#)
        cast.sheetClosed()
        XCTAssertEqual(cast.phase, .idle)
    }

    func testStopWithoutConnectionSaysItCouldNotStop() {
        play()
        cast.connectionLost()
        XCTAssertFalse(cast.stop())
        XCTAssertNotNil(failure)
        XCTAssertTrue(cast.canRetry)
        // El video sigue en el equipo: T-Box lo recuerda para poder retomarlo.
        XCTAssertNotNil(UserDefaults.standard.data(forKey: "cast.session"))
    }

    func testStopWithConnectionStops() {
        play()
        XCTAssertTrue(cast.stop())
        XCTAssertEqual(cast.phase, .idle)
        XCTAssertNil(UserDefaults.standard.data(forKey: "cast.session"))
    }

    func testFinishedVideoDoesNotReconnect() {
        play()
        media(#"{"mediaSessionId":1,"playerState":"IDLE","idleReason":"FINISHED"}"#)
        cast.connectionLost()
        XCTAssertFalse(cast.reconnecting)
        XCTAssertTrue(cast.stop())
        XCTAssertEqual(cast.phase, .idle)
    }

    func testManualAddress() {
        XCTAssertNotNil(CastDevice.manual(" 192.168.1.20 "))
        XCTAssertNil(CastDevice.manual("http://192.168.1.20"))
        XCTAssertNil(CastDevice.manual("192.168.1 20"))
        XCTAssertNil(CastDevice.manual(""))
    }
}
