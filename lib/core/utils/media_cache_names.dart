import '../../models/attachment.dart';
import 'media_cache.dart';

enum MediaCacheKind { photo, video, voice, file, kept }

const List<String> _photoPrefixes = ['photo_', 'avatar_', 'audioart_'];
const List<String> _videoPrefixes = [
  'video_',
  'videopreview_',
  'gif_',
  'story_',
];
final RegExp _voiceName = RegExp(r'^-?\d+\.ogg$');

String photoCacheName(PhotoAttachment photo, String url) =>
    'photo_${photo.photoId ?? (url.hashCode & 0x7fffffff)}.jpg';

String avatarCacheName(String url) => 'avatar_${url.hashCode & 0x7fffffff}.jpg';

String videoCacheName(VideoAttachment video, String messageId) =>
    'video_${video.videoId ?? messageId}.mp4';

String videoPreviewCacheName(int? videoId) => 'videopreview_$videoId.mp4';

String gifCacheName(int photoId) => 'gif_$photoId.mp4';

String storyVideoCacheName(int ownerId, int storyId) =>
    'story_${ownerId}_$storyId.mp4';

String voiceCacheName({
  required int accountId,
  required int chatId,
  required String messageId,
  int? audioId,
}) => 'voice_${accountId}_${chatId}_${messageId}_${audioId ?? 0}.ogg';

MediaCacheKind mediaCacheKindOf(String name) {
  if (name.startsWith(MediaCache.keptPrefix)) return MediaCacheKind.kept;
  if (_photoPrefixes.any(name.startsWith)) return MediaCacheKind.photo;
  if (_videoPrefixes.any(name.startsWith)) return MediaCacheKind.video;
  if (_voiceName.hasMatch(name) ||
      (name.startsWith('voice_') && name.endsWith('.ogg'))) {
    return MediaCacheKind.voice;
  }
  return MediaCacheKind.file;
}
