import 'package:image_picker/image_picker.dart';

/// 一次取图的结果。只带字节和文件名：类型由服务端判定，客户端不报。
///
/// `filename` 必须保留真实后缀（取自 `XFile.name`）：后端 `FileServiceImpl`
/// 只按文件扩展名判定类型并做白名单校验（jpg/jpeg/png/gif/webp 等），
/// 换成固定名或丢掉后缀会让上传直接被拒或被判成错误类型。
typedef PickedImage = ({List<int> bytes, String filename});

/// 取头像的图片来源。抽成接口是为了让 widget 测试不必真的开相册/相机。
///
/// image_picker 只有这一个 import 点：测试里 override `avatarSourceProvider`
/// 换成假实现即可，页面代码不感知插件存在。
///
/// 契约：两个方法都只在“用户取消”时返回 null；其它失败（权限被拒的
/// `PlatformException`、读文件失败的 `PathNotFoundException`）会直接抛给调用方，
/// 调用方必须 try/catch 并展示文案——这里不吞掉也不翻译，措辞归调用方决定。
abstract interface class AvatarSource {
  /// 只有用户取消返回 null，不抛异常；其它失败会抛出，见上面的契约。
  ///
  /// 取消是正常分支（弹了相册又退回来），调用方按“什么都不做”处理，
  /// 不该把它渲染成错误提示。
  Future<PickedImage?> fromGallery();

  Future<PickedImage?> fromCamera();
}

/// 走系统相册/相机的实现。
class ImagePickerAvatarSource implements AvatarSource {
  const ImagePickerAvatarSource();

  @override
  Future<PickedImage?> fromGallery() => _pick(ImageSource.gallery);

  @override
  Future<PickedImage?> fromCamera() => _pick(ImageSource.camera);

  Future<PickedImage?> _pick(ImageSource source) async {
    final file = await ImagePicker().pickImage(source: source);
    if (file == null) return null;
    return (bytes: await file.readAsBytes(), filename: file.name);
  }
}
