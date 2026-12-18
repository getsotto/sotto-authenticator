package dev.getsotto.authenticator

import android.content.ActivityNotFoundException
import android.content.ContentResolver
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.material3.Button
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.IOException

@Composable
internal fun DocumentSaveExperiment() {
    val resolver = LocalContext.current.contentResolver
    val scope = rememberCoroutineScope()
    var busy by remember { mutableStateOf(false) }
    // The completed result survives rotation. The in-progress message is shown from `busy` instead, because a
    // rotation cancels the running save and a saved "checking" message would then never be replaced.
    var result by rememberSaveable { mutableStateOf("") }
    val picker = rememberLauncherForActivityResult(
        ActivityResultContracts.CreateDocument("application/octet-stream"),
    ) { uri ->
        when {
            uri == null -> result = "Save cancelled."
            uri.scheme != ContentResolver.SCHEME_CONTENT -> result = "Unsupported document location."
            else -> scope.launch {
                busy = true
                try {
                    withContext(Dispatchers.IO) {
                        writeAndVerifyDocument(
                            bytes = "Sotto Authenticator synthetic save fixture\n".encodeToByteArray(),
                            openOutput = { resolver.openOutputStream(uri, "wt") },
                            reopenInput = { resolver.openInputStream(uri) },
                        )
                    }
                    result = "Synthetic document saved and verified."
                } catch (_: IOException) {
                    result = "Save failed. The selected document could not be verified."
                } catch (_: SecurityException) {
                    result = "Save failed. Access to the selected document was denied."
                } catch (cancelled: CancellationException) {
                    throw cancelled
                } catch (_: RuntimeException) {
                    result = "Save failed. The selected provider could not complete the request."
                } finally {
                    busy = false
                }
            }
        }
    }
    Button(enabled = !busy, onClick = {
        result = ""
        try {
            picker.launch("sotto-test-document.bin")
        } catch (_: ActivityNotFoundException) {
            result = "Document picker unavailable."
        }
    }) {
        Text("Save synthetic test document")
    }
    if (busy) {
        Text("Writing and checking the document…")
    } else if (result.isNotEmpty()) {
        Text(result)
    }
}
