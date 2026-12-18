import UIKit
import Capacitor

/// Bridge view controller for PlanForge. Registers the app-local
/// PlanForgeBridgePlugin plugin before the page loads.
class ViewController: CAPBridgeViewController {
    override func capacitorDidLoad() {
        bridge?.registerPluginInstance(PlanForgeBridgePlugin())
    }
}
