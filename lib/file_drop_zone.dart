import 'dart:async';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';

/// Validate the selection without reading the file contents into memory.
Future<File> validateDroppedFile(List<String> paths) async {
  if (paths.length != 1 || paths.single.trim().isEmpty) {
    throw const FormatException('Drop one file at a time.');
  }
  final file = File(paths.single);
  if (await FileSystemEntity.type(file.path) != FileSystemEntityType.file) {
    throw const FormatException('Choose a readable file, not a folder.');
  }
  return file;
}

class FileDropZone extends StatefulWidget {
  const FileDropZone({super.key, required this.enabled, required this.nativeDrop,
    required this.hasFile, required this.onFiles, required this.child});

  final bool enabled, nativeDrop, hasFile;
  final Future<void> Function(List<String> paths) onFiles;
  final Widget child;

  @override
  State<FileDropZone> createState() => _FileDropZoneState();
}

class _FileDropZoneState extends State<FileDropZone> {
  bool hovering = false;

  @override
  void didUpdateWidget(covariant FileDropZone oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) hovering = false;
  }

  void setHover(bool value) {
    if (mounted && hovering != value) setState(() => hovering = value);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final active = widget.enabled && hovering;
    final surface = AnimatedContainer(
      key: const Key('file-drop-zone'),
      duration: const Duration(milliseconds: 120),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: active ? colors.primaryContainer : colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: active ? colors.primary : colors.outlineVariant,
          width: active ? 2 : 1,
        ),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (!widget.hasFile || active) ...[
          Icon(Icons.file_upload_outlined, size: 32, color: colors.primary),
          const SizedBox(height: 6),
          Text(active ? 'Drop to select' : 'Drop file here',
            textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
        ],
        widget.child,
      ]),
    );
    if (!widget.nativeDrop) return surface;
    return DropTarget(
      enable: widget.enabled,
      onDragEntered: (_) => setHover(widget.enabled),
      onDragExited: (_) => setHover(false),
      onDragDone: (details) {
        setHover(false);
        if (widget.enabled) {
          unawaited(widget.onFiles(details.files.map((file) => file.path).toList()));
        }
      },
      child: surface,
    );
  }
}
