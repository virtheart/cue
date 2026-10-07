/// 一次上传的结果，字段与后端 `FileVO` 一致。
///
/// `key` 是要存进业务字段的东西，`url` 只用于当场回显——库里存 key 不存 URL。
class FileVO {
  const FileVO({
    required this.key,
    required this.url,
    required this.size,
    required this.width,
    required this.height,
    required this.contentType,
  });

  factory FileVO.fromJson(Map<String, dynamic> json) => FileVO(
    key: json['key'] as String? ?? '',
    url: json['url'] as String? ?? '',
    size: (json['size'] as num?)?.toInt() ?? 0,
    // 非图片（gif/webp/文档）后端不解码，这里给 0：0 表示"没报"，不是"零尺寸"。
    width: (json['width'] as num?)?.toInt() ?? 0,
    height: (json['height'] as num?)?.toInt() ?? 0,
    contentType: json['contentType'] as String? ?? '',
  );

  final String key;
  final String url;
  final int size;
  final int width;
  final int height;
  final String contentType;
}
