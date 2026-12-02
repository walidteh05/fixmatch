import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme/app_colors.dart';
import '../../technician_providers.dart';

class TechnicianAvatar extends ConsumerStatefulWidget {
  const TechnicianAvatar({
    super.key,
    required this.profileId,
    this.path,
    this.radius = 34,
    this.refreshInterval = const Duration(minutes: 55),
    this.imageBuilder,
  });
  final String profileId;
  final String? path;
  final double radius;
  final Duration refreshInterval;
  final Widget Function(String url, VoidCallback onError)? imageBuilder;

  @override
  ConsumerState<TechnicianAvatar> createState() => _TechnicianAvatarState();
}

class _TechnicianAvatarState extends ConsumerState<TechnicianAvatar> {
  Timer? _refreshTimer;
  String? _url;
  Object? _error;
  bool _loading = false;
  bool _retriedImageError = false;

  @override
  void initState() {
    super.initState();
    _loadUrl();
  }

  @override
  void didUpdateWidget(covariant TechnicianAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path ||
        oldWidget.profileId != widget.profileId) {
      _refreshTimer?.cancel();
      _url = null;
      _error = null;
      _retriedImageError = false;
      _loadUrl();
    }
  }

  Future<void> _loadUrl() async {
    final path = widget.path;
    if (path == null || path.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final url = await ref
          .read(technicianProfileRepositoryProvider)
          .avatarUrl(path);
      if (!mounted) return;
      setState(() {
        _url = url;
        _loading = false;
        _error = null;
      });
      _refreshTimer?.cancel();
      _refreshTimer = Timer(widget.refreshInterval, _loadUrl);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error;
      });
    }
  }

  void _onImageError() {
    if (_retriedImageError) {
      setState(() => _error = StateError('Could not load profile photo.'));
      return;
    }
    _retriedImageError = true;
    _refreshTimer?.cancel();
    _loadUrl();
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final radius = widget.radius;
    final path = widget.path;
    final isEmpty = path == null || path.isEmpty;
    return SizedBox.square(
      dimension: radius * 2,
      child: ClipOval(
        child: ColoredBox(
          color: AppColors.primarySurface,
          child: isEmpty
              ? Icon(
                  Icons.handyman_outlined,
                  color: AppColors.primary,
                  size: radius,
                )
              : _loading
              ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
              : _error != null || _url == null
              ? Tooltip(
                  message: 'Could not load photo. Tap to retry.',
                  child: IconButton(
                    onPressed: _loadUrl,
                    icon: Icon(
                      Icons.broken_image_outlined,
                      color: AppColors.textSecondary,
                      size: radius,
                    ),
                  ),
                )
              : widget.imageBuilder?.call(_url!, _onImageError) ??
                    Image.network(
                      _url!,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) {
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted) _onImageError();
                        });
                        return Icon(
                          Icons.person_outline,
                          color: AppColors.textSecondary,
                          size: radius,
                        );
                      },
                    ),
        ),
      ),
    );
  }
}
