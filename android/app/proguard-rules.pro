# Keep OkHttp
-dontwarn okhttp3.**
-dontwarn okio.**
-keepattributes Signature, InnerClasses, EnclosingMethod
-keepattributes RuntimeVisibleAnnotations, RuntimeVisibleParameterAnnotations

# Keep RitalAI data models if serialized reflectively
-keep class com.ritalai.app.core.model.** { *; }
