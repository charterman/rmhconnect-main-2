import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:rmhconnect/theme.dart';

/// A photo taken with the camera right now; uploading an existing picture
/// isn't offered. Used to verify who is applying to volunteer.
class LivePhotoField extends StatelessWidget {
  final File? photo;
  final ValueChanged<File> onChanged;
  final String? errorText;

  const LivePhotoField({
    super.key,
    required this.photo,
    required this.onChanged,
    this.errorText,
  });

  Future<void> _take(BuildContext context) async {
    try {
      final shot = await ImagePicker().pickImage(
        source: ImageSource.camera, // camera only: no photo uploads
        preferredCameraDevice: CameraDevice.front,
        // Small enough to store in the database (about 50–100 KB).
        imageQuality: 60,
        maxWidth: 640,
        maxHeight: 640,
      );
      if (shot != null) onChanged(File(shot.path));
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              'Could not open the camera. Allow camera access in Settings. ($e)')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasError = errorText != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Photo of you',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
        const SizedBox(height: 4),
        const Text(
          'Take a clear photo of your face now. Staff use it to recognise you at events. Uploading an existing photo isn\'t allowed.',
          style: TextStyle(fontSize: 12.5, color: CharityConnectTheme.secondaryTextColor),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                color: Colors.grey.shade200,
                borderRadius: BorderRadius.circular(48),
                border: Border.all(
                    color: hasError ? CharityConnectTheme.errorColor : Colors.grey.shade300,
                    width: 2),
                image: photo == null
                    ? null
                    : DecorationImage(image: FileImage(photo!), fit: BoxFit.cover),
              ),
              child: photo == null
                  ? const Icon(Icons.person, size: 44, color: Colors.grey)
                  : null,
            ),
            const SizedBox(width: 16),
            OutlinedButton.icon(
              onPressed: () => _take(context),
              icon: const Icon(Icons.photo_camera_outlined),
              label: Text(photo == null ? 'Take photo' : 'Retake'),
            ),
          ],
        ),
        if (hasError)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(errorText!,
                style: const TextStyle(color: CharityConnectTheme.errorColor, fontSize: 12)),
          ),
      ],
    );
  }
}
