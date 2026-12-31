# Google's text reader finds these by name while the app runs, so shrinking must leave them alone. Without this, scanning fails.
-keep class * implements com.google.firebase.components.ComponentRegistrar { <init>(); }
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_** { *; }
