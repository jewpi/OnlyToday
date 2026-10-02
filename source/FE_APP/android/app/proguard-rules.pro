# 카카오 지도 SDK 보존 규칙
#
# libK3fAndroid.so 가 자바 클래스를 이름 문자열로 찾는다(JNI FindClass).
# R8 은 그 참조를 볼 수 없으므로 "아무도 안 쓴다" 고 판단해 지우거나 이름을
# 바꾼다. 그러면 네이티브가 찾지 못해 프로세스가 통째로 죽는다.
#
#   java.lang.ClassNotFoundException: com.kakao.vectormap.internal.MapViewHolder
#     at EngineHandler.nativeInit()
#
# 카카오 AAR 에 consumer 규칙이 들어있지 않아 여기서 직접 잡아 준다.
-keep class com.kakao.vectormap.** { *; }
-keep interface com.kakao.vectormap.** { *; }
-keepclassmembers class com.kakao.vectormap.** { *; }

# 플러그인의 플랫폼 뷰·메서드 채널 진입점.
-keep class kr.yhs.flutter_kakao_maps.** { *; }

# 카카오 로그인 SDK 도 같은 방식으로 리플렉션을 쓴다. 지금은 동작하지만
# R8 규칙이 바뀌면 조용히 깨질 수 있어 함께 잡아 둔다.
-keep class com.kakao.sdk.** { *; }
-keep class com.kakao.auth.** { *; }

# 네이티브 메서드를 가진 클래스는 이름이 유지되어야 JNI 가 찾는다.
-keepclasseswithmembernames class * {
    native <methods>;
}
