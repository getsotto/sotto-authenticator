#!/usr/bin/env bash
set -euo pipefail

# Check if adb is available
if ! command -v adb &> /dev/null; then
    echo "Error: adb command not found. Please install Android SDK Platform-Tools or put adb on PATH." >&2
    exit 1
fi

# Check if any device is connected and authorized
if [[ -n "${ANDROID_SERIAL:-}" ]]; then
    # Specific device requested via ANDROID_SERIAL
    if ! adb -s "$ANDROID_SERIAL" get-state &> /dev/null; then
        echo "Error: No device found with serial $ANDROID_SERIAL." >&2
        echo "Please check if the device is connected and authorized." >&2
        exit 1
    fi
    
    state=$(adb -s "$ANDROID_SERIAL" get-state)
    if [[ "$state" != "device" ]]; then
        echo "Error: Device $ANDROID_SERIAL is in state: $state" >&2
        if [[ "$state" == "offline" ]]; then
            echo "The device is offline. Please restart the device or emulator." >&2
        elif [[ "$state" == "unauthorized" ]]; then
            echo "The device is unauthorized. Please allow USB debugging on the device." >&2
        fi
        exit 1
    fi
    echo "Device $ANDROID_SERIAL is ready."
else
    # No specific device requested, check for any ready device
    devices=$(adb devices | awk 'NR>1 && $2=="device" {print $1}')
    if [[ -z "$devices" ]]; then
        echo "Error: No authorized Android devices found." >&2
        echo "Please connect a device or start an emulator, and ensure USB debugging is authorized." >&2
        exit 1
    fi
    
    # Check if any device is ready
    ready_device=""
    for device in $devices; do
        if [[ "$(adb -s "$device" get-state)" == "device" ]]; then
            ready_device="$device"
            break
        fi
    done
    
    if [[ -z "$ready_device" ]]; then
        echo "Error: Found connected devices but none are in 'device' state." >&2
        echo "Devices found: $(adb devices | awk 'NR>1 {print $1 ":" $2}')" >&2
        echo "Please check device status and authorization." >&2
        exit 1
    fi
    echo "Device $ready_device is ready."
fi
