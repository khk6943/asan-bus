# 아산·천안 버스

충남 아산시와 천안시 버스를 한 앱에서 보는 안드로이드 앱 (Flutter).

## 기능

- **실시간 도착 정보**: 정류장에 오는 버스, 남은 시간·정류장 수, 30초마다 자동 새로고침
- **아산·천안 정류장 통합**: 같은 정류장이 두 도시 데이터에 따로 있으면 위치로 묶어서 두 도시 버스를 함께 보여줌
- **검색**: 정류장 이름·번호, 버스 번호 (아산·천안 동시 검색)
- **내 주변**: 지도에 가까운 정류장 표시, 지도를 옮겨 다른 곳 검색
- **노선 상세**: 지나는 정류장 목록, 지금 버스 위치(목록·지도), 첫차·막차·배차
- **즐겨찾기**: 정류장·노선 (폰에만 저장)
- **저상버스 표시**

데이터: 국토교통부 TAGO 버스 API (공공데이터포털). 지도: OpenStreetMap.

## API 키

공공데이터포털(data.go.kr)에서 아래 4개 API를 활용신청하고, 마이페이지의 **일반 인증키(Decoding)** 를 씁니다.

- 국토교통부_(TAGO)_버스도착정보 (15098530)
- 국토교통부_(TAGO)_버스위치정보 (15098533)
- 국토교통부_(TAGO)_버스노선정보 (15098529)
- 국토교통부_(TAGO)_버스정류소정보 (15098534)

**키는 저장소에 절대 커밋하지 않습니다.** 넣는 방법은 셋 중 하나:

1. **GitHub에서 빌드할 때 (추천)**: 저장소 Settings → Secrets and variables → Actions → New repository secret, 이름 `TAGO_API_KEY`, 값에 키
2. **직접 빌드할 때**: `flutter run --dart-define=TAGO_API_KEY=발급받은키`
3. **앱에서**: 오른쪽 위 ⚙️ 설정 → 인증키 붙여넣기 → 저장 (폰에만 저장됨)

## 안드로이드 폰에 설치하기

### 방법 A: GitHub가 만든 APK 받기 (컴퓨터 개발 환경 필요 없음)

1. 저장소의 **Actions** 탭 → 가장 최근 "Android APK" 실행 클릭
2. 아래쪽 **Artifacts** 의 `asan-bus-apk` 다운로드 (zip) → 압축을 풀면 `app-release.apk`
3. APK를 폰으로 옮겨서 (카카오톡 나에게 보내기, 구글 드라이브, USB 등) 폰에서 열기
4. "출처를 알 수 없는 앱 설치" 허용 → 설치

> 새 버전을 설치할 때 "패키지가 기존 패키지와 충돌" 오류가 나면 기존 앱을 지우고 다시 설치하세요. (아직 정식 서명 키가 없어서 빌드마다 서명이 달라요)

### 방법 B: 컴퓨터에서 직접 실행

1. [Flutter 설치](https://docs.flutter.dev/get-started/install) + Android Studio 설치
2. 폰에서 개발자 옵션 → USB 디버깅 켜고 USB로 연결
3. ```
   flutter pub get
   flutter run --dart-define=TAGO_API_KEY=발급받은키
   ```

## 개발

```
flutter analyze
flutter test
```

구조:

- `lib/api/tago_client.dart` TAGO API 호출 (빈 응답·연결 끊김 시 재시도)
- `lib/services/stop_merger.dart` 아산·천안 정류장 묶기 규칙
- `lib/screens/` 화면들
