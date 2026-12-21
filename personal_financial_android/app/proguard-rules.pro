# Keep generic signatures, annotations, and enclosing class info required by Retrofit & Kotlinx Serialization.
-keepattributes Signature, InnerClasses, EnclosingMethod, RuntimeVisibleAnnotations, RuntimeVisibleParameterAnnotations, AnnotationDefault

# Retrofit OpenAPI-generated service interfaces
-keep interface com.mtirao.personalfinancial.api.apis.** { *; }

# Kotlinx Serialization: keep @Serializable classes, their generated $serializer, and Companion.serializer()
-keep,includedescriptorclasses class com.mtirao.personalfinancial.**$$serializer { *; }
-keepclassmembers class com.mtirao.personalfinancial.** {
    *** Companion;
}
-keepclasseswithmembers class com.mtirao.personalfinancial.**$Companion {
    kotlinx.serialization.KSerializer serializer(...);
}
-keep @kotlinx.serialization.Serializable class com.mtirao.personalfinancial.** { *; }
-keepclassmembers enum com.mtirao.personalfinancial.** {
    public static **[] values();
    public static ** valueOf(java.lang.String);
}

# Custom serializers & OpenAPI serializer infrastructure
-keep class com.mtirao.personalfinancial.api.infrastructure.** { *; }
-keep class com.mtirao.personalfinancial.core.model.BigDecimalSerializer { *; }

# osmdroid (OpenStreetMap)
-keep class org.osmdroid.** { *; }
-dontwarn org.osmdroid.**
