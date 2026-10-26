# Flutter and plugins supply their own consumer rules. Keep app rules narrow so
# R8 can optimize and obfuscate DEX code in release builds.
# Notification schedules are persisted as Gson models and restored reflectively.
-keepattributes Signature,*Annotation*
-keep class com.dexterous.flutterlocalnotifications.models.** { *; }
