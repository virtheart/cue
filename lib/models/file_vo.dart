/// 一次上传的结果，字段与后端 `FileVO` 一致。
///
/// 这里**没有 url**：桶是私有的，上传响应给不出一个能长期用的地址，留着只会诱使有人把
/// URL 写进业务字段（那正是以前的脏数据来源）。要显示就再走一次业务接口，由它现签。
///
/// 也**没有 width/height**：图片原样落桶、尺寸在取的时候按档现出，服务端不再解码，
/// 所以给不出也不该给——原来那两个字段是压缩那一路顺手读回来的。
class FileVO {
  const FileVO({
    required this.key,
    required this.size,
    required this.contentType,
  });

  factory FileVO.fromJson(Map<String, dynamic> json) => FileVO(
    key: json['key'] as String? ?? '',
    size: (json['size'] as num?)?.toInt() ?? 0,
    contentType: json['contentType'] as String? ?? '',
  );

  final String key;
  final int size;
  final String contentType;
}
