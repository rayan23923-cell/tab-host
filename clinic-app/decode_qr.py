import cv2
import sys

# Read the image
img_path = r'C:\Users\asus\.gemini\antigravity\brain\bb07af56-7328-4c38-9ab8-751c46fafd49\uploaded_image_1767544866186.jpg'
img = cv2.imread(img_path)

# Initialize QR code detector
detector = cv2.QRCodeDetector()

# Detect and decode
data, bbox, _ = detector.detectAndDecode(img)

if data:
    print("QR Code Content:")
    print(data)
    
    # If it's a Gudea URL, extract the hash
    if 'gudea.gov.iq/qr/' in data:
        hash_value = data.split('/qr/')[-1]
        print(f"\nExtracted Hash:")
        print(hash_value)
        print(f"\nHash Length: {len(hash_value)} characters")
else:
    print("No QR code detected")
