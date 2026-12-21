/// TAGO 응답은 같은 필드가 숫자/문자열로 섞여 오기 때문에 안전하게 변환한다.
String asString(Object? v) => v == null ? '' : v.toString().trim();

int? asInt(Object? v) {
  if (v == null) return null;
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse(v.toString().trim());
}

double? asDouble(Object? v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString().trim());
}
