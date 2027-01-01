#!/bin/sh
# Sends the same push to a simulator every 8 seconds, for CourierUITests/PushTests.
# Usage: ios/push-loop.sh [simulator id]
file="$(dirname "$0")/../docs/push/order-cancelled.apns"
while true; do
    xcrun simctl push "${1:-booted}" com.kkllchkv.courier "$file"
    sleep 8
done
