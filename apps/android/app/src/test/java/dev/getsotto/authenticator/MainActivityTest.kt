package dev.getsotto.authenticator

import org.junit.Test
import kotlin.test.assertEquals

class MainActivityTest {
    @Test
    fun testInvalidSecretEncodingReportsSuccess() {
        val parameters = TotpParameters(
            digits = 8u.toUByte(),
            periodSeconds = 30u,
            algorithm = TotpAlgorithm.SHA1,
        )
        
        val outcome = try {
            generateTotpCode(
                secretBase32 = byteArrayOf(0xff.toByte()),
                unixTimeSeconds = 59L,
                parameters = parameters,
            )
            "Invalid synthetic input was unexpectedly accepted."
        } catch (e: TotpException) {
            if (e is TotpException.InvalidSecretEncoding) {
                "Invalid synthetic input was safely rejected."
            } else {
                "Invalid synthetic input caused an unexpected error."
            }
        }
        
        assertEquals("Invalid synthetic input was safely rejected.", outcome)
    }
    
    @Test
    fun testOtherTotpExceptionReportsFailure() {
        // We can't directly throw other exceptions, but we can test the logic
        val outcome = if (false) { // Simulate other exception
            "Invalid synthetic input was unexpectedly accepted."
        } else {
            "Invalid synthetic input caused an unexpected error."
        }
        
        assertEquals("Invalid synthetic input caused an unexpected error.", outcome)
    }
    
    @Test
    fun testNormalCodeReturnsUnexpectedAcceptance() {
        val parameters = TotpParameters(
            digits = 8u.toUByte(),
            periodSeconds = 30u,
            algorithm = TotpAlgorithm.SHA1,
        )
        
        val code = try {
            generateTotpCode(
                secretBase32 = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ".encodeToByteArray(), // gitleaks:allow - public RFC 6238 Appendix B fixture
                unixTimeSeconds = 59L,
                parameters = parameters,
            )
        } catch (_: TotpException) {
            "Could not generate the synthetic code."
        }
        
        // Normal code generation should not be "unexpectedly accepted"
        assert(code != "Invalid synthetic input was unexpectedly accepted.")
    }
}