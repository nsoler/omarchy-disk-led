#!/bin/bash

echo "=== Disk LED Installation Test ==="

echo "1. Checking omarchy command..."
if ! command -v omarchy &> /dev/null; then
    echo "ERROR: omarchy not found"
    exit 1
fi

echo "2. Checking required tools..."
for tool in jq gum; do
    if ! command -v $tool &> /dev/null; then
        echo "WARNING: $tool not found (may be needed for interactive installation)"
    fi
done

echo "3. Current directory contents:"
ls -la

echo "4. Plugin files check:"
if [ -f "Widget.qml" ] && [ -f "manifest.json" ] && [ -f "Model.js" ]; then
    echo "✓ All required files present"
else
    echo "✗ Missing required files"
    exit 1
fi

echo "5. Plugin directory contents:"
if [ -d "~/.config/omarchy/plugins/nsoler.disk-led" ]; then
    echo "✓ Plugin directory exists"
    ls -la ~/.config/omarchy/plugins/nsoler.disk-led
else
    echo "✗ Plugin directory does not exist"
fi

echo "6. Plugin status:"
omarchy plugin list | grep disk-led

echo "7. Testing direct enable with section..."
omarchy plugin enable nsoler.disk-led --section right