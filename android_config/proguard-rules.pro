# PDFBox-Android optional JPEG2000 dependency (not bundled unless added separately)
-dontwarn com.gemalto.jp2.**

# Keep PDFBox-Android & BouncyCastle classes used via reflection for PDF lock/unlock/text
-keep class com.tom_roush.pdfbox.** { *; }
-keep class com.tom_roush.harmony.** { *; }
-keep class org.bouncycastle.** { *; }
-dontwarn com.tom_roush.pdfbox.**
-dontwarn com.tom_roush.harmony.**
-dontwarn org.bouncycastle.**

# Keep bundled offline OpenCV classes and JNI native methods
-keep class org.opencv.** { *; }
-dontwarn org.opencv.**
-keepclasseswithmembernames class * {
    native <methods>;
}
-keep class * extends java.lang.ClassLoader
