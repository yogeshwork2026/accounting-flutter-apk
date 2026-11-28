package `in`.accountingproject.accounting

import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage

// Round 81: Firebase Cloud Messaging for Pending Orders / SPH Orders and approvals.
// App closed / in the background: Android shows the server's notification by itself (channel "orders"); a tap opens
// MainActivity with the message data, which goes to Dart (Push.onOpen). App in front: nothing is shown here – the live
// connection already put the message in the app.
class PushService : FirebaseMessagingService() {
    override fun onNewToken(token: String) {
        MainActivity.sendToDart("onToken", token)
    }

    override fun onMessageReceived(message: RemoteMessage) {
        // only reached while the app is in front (or for data-only messages): the app shows it itself
    }
}
