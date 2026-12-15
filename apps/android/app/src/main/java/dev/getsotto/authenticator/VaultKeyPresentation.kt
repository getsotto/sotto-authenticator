package dev.getsotto.authenticator

internal val VaultKeyMode.policyLabel: String
    get() = when (this) {
        VaultKeyMode.BIOMETRIC_PER_OPERATION -> "per-operation biometric policy"
        VaultKeyMode.BIOMETRIC_OR_CREDENTIAL -> "biometric or device-credential policy"
    }

internal val VaultKeyMode.usePolicyLabel: String
    get() = "Use $policyLabel"

internal val VaultKeyMode.selectedPolicyLabel: String
    get() = "Selected policy: $policyLabel"

internal val VaultKeyMode.selectedPolicyMessage: String
    get() = "Selected $policyLabel."
