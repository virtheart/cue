import '../models/file_vo.dart';
import '../network/http.dart';

/// `/file/upload` 端点：图片由服务端压到限宽 1024 并保持原格式，客户端不再压一遍。
class FileApi {
  const FileApi(this._http);

  final Http _http;

  static const _upload = '/file/upload';

  /// 后端 multipart 的字节上限：与 `CueServer/src/main/resources/application.yaml:28` 的
  /// `max-file-size` 同值。超了不是被压小，是整趟请求被拒。
  static const maxUploadBytes = 10 * 1024 * 1024;

  /// 返回的 `key` 才是要存进业务字段的东西。
  ///
  /// 前提是 `filename` 带着服务端白名单里的扩展名（png/jpg/jpeg/gif/webp/pdf/txt/md/docx）：
  /// 后缀认不出来的直接 400「不支持的文件类型」，服务端不看字节内容。
  Future<FileVO> upload({required List<int> bytes, required String filename}) =>
      _http.postFile(
        _upload,
        bytes: bytes,
        filename: filename,
        decode: (data) => FileVO.fromJson(data as Map<String, dynamic>),
      );
}
