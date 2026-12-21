import 'dart:async';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'transfer.dart';
import 'app_language.dart';

/// Validate the selection without reading the file contents into memory.
Future<List<File>> validateDroppedFiles(List<String> paths) async {
  if (paths.isEmpty || paths.length > maxBatchFiles) {
    throw FormatException('Choose 1 to $maxBatchFiles files.');
  }
  final files = <File>[];
  for (final path in paths) {
    if (path.trim().isEmpty || await FileSystemEntity.type(path) != FileSystemEntityType.file) {
      throw const FormatException('Choose readable files, not folders.');
    }
    files.add(File(path));
  }
  return files;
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
          AppText(active ? 'Drop to select' : 'Drop files here',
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
