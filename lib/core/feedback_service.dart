import 'package:vibration/vibration.dart';

class FeedbackService {
  // static final AudioPlayer _audioPlayer = AudioPlayer();

  static Future<void> playSuccess() async {
    // Play a pleasant beep or success sound
    // Note: You needs actual asset files for this to work perfectly.
    // For now we assume 'assets/sounds/success.mp3' exists or we skip if not.
    // Ideally we'd bundle these assets.
    try {
      // await _audioPlayer.play(AssetSource('sounds/success.mp3'));
      // Fallback or system sound simulation isn't easy without assets.
      // We will rely on vibration for now if no assets.
    } catch (e) {
      // Ignore
    }

    if (await Vibration.hasVibrator()) {
      Vibration.vibrate(duration: 50, amplitude: 128);
    }
  }

  static Future<void> playError() async {
    try {
      // await _audioPlayer.play(AssetSource('sounds/error.mp3'));
    } catch (e) {
      // Ignore
    }

    if (await Vibration.hasVibrator()) {
      // Double vibration for error
      Vibration.vibrate(pattern: [0, 50, 100, 50]);
    }
  }
}
