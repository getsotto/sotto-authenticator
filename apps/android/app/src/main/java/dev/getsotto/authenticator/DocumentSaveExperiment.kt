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
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.IOException

private class SaveSample(val fileName: String, val bytes: ByteArray, val label: String)

private val SAVE_SAMPLES = listOf(
    SaveSample(
        fileName = "sotto-test-document.bin",
        bytes = "Sotto Authenticator synthetic save fixture\n".encodeToByteArray(),
        label = "Save synthetic test document",
    ),
    SaveSample(
        fileName = "sotto-test-document-16385.bin",
        bytes = ByteArray(16_385) { it.toByte() },
        label = "Save 16,385-byte test document",
    ),
)

@Composable
internal fun DocumentSaveExperiment() {
    val resolver = LocalContext.current.contentResolver
    val scope = rememberCoroutineScope()
    var busy by remember { mutableStateOf(false) }
    var status by remember { mutableStateOf("") }
    var selected by remember { mutableStateOf(SAVE_SAMPLES.first()) }
    val picker = rememberLauncherForActivityResult(
        ActivityResultContracts.CreateDocument("application/octet-stream"),
    ) { uri ->
        val sample = selected
        when {
            uri == null -> status = "Save cancelled."
            uri.scheme != ContentResolver.SCHEME_CONTENT -> status = "Unsupported document location."
            else -> scope.launch {
                busy = true
                status = "Writing and checking the document…"
                try {
                    withContext(Dispatchers.IO) {
                        writeAndVerifyDocument(
                            bytes = sample.bytes,
                            openOutput = { resolver.openOutputStream(uri, "wt") },
                            reopenInput = { resolver.openInputStream(uri) },
                        )
                    }
                    status = "Synthetic document saved and verified."
                } catch (_: IOException) {
                    status = "Save failed. The selected document could not be verified."
                } catch (_: SecurityException) {
                    status = "Save failed. Access to the selected document was denied."
                } catch (cancelled: CancellationException) {
                    throw cancelled
                } catch (_: RuntimeException) {
                    status = "Save failed. The selected provider could not complete the request."
                } finally {
                    busy = false
                }
            }
        }
    }
    for (sample in SAVE_SAMPLES) {
        Button(enabled = !busy, onClick = {
            status = ""
            selected = sample
            try {
                picker.launch(sample.fileName)
            } catch (_: ActivityNotFoundException) {
                status = "Document picker unavailable."
            }
        }) {
            Text(sample.label)
        }
    }
    if (status.isNotEmpty()) Text(status)
}
