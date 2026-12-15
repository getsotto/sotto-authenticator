package dev.getsotto.authenticator

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test

class VaultKeyPresentationTest {
    @Test
    fun perOperationPolicyUsesTheButtonLanguage() {
        assertPolicyLanguage(
            mode = VaultKeyMode.BIOMETRIC_PER_OPERATION,
            button = "Use per-operation biometric policy",
            selected = "Selected policy: per-operation biometric policy",
            status = "Selected per-operation biometric policy.",
        )
    }

    @Test
    fun credentialFallbackPolicyUsesTheButtonLanguage() {
        assertPolicyLanguage(
            mode = VaultKeyMode.BIOMETRIC_OR_CREDENTIAL,
            button = "Use biometric or device-credential policy",
            selected = "Selected policy: biometric or device-credential policy",
            status = "Selected biometric or device-credential policy.",
        )
    }

    private fun assertPolicyLanguage(
        mode: VaultKeyMode,
        button: String,
        selected: String,
        status: String,
    ) {
        val visibleText = listOf(mode.usePolicyLabel, mode.selectedPolicyLabel, mode.selectedPolicyMessage)

        assertEquals(button, mode.usePolicyLabel)
        assertEquals(selected, mode.selectedPolicyLabel)
        assertEquals(status, mode.selectedPolicyMessage)
        visibleText.forEach { assertFalse(it.contains(mode.name)) }
    }
}
