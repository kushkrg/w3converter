# PdfBox-Android: optional JPEG 2000 decoder and public-key encryption classes are not
# bundled; the library works without them. Keep the library whole: it reads its fonts,
# glyph lists and CMaps by name.
-dontwarn com.gemalto.jp2.**
-dontwarn org.bouncycastle.**
-dontwarn javax.xml.bind.**
-keep class com.tom_roush.** { *; }
