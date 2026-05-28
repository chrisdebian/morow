import 'package:flutter/material.dart';
import 'package:morow/onboarding/activity_profile_screen.dart';

/// The five OSM designation values MOROW recognises for UK PRoW.
enum ProwDesignation {
  publicFootpath,
  publicBridleway,
  byway,
  restrictedByway,
  publicCycleway;

  static ProwDesignation? fromOsmValue(String? value) {
    return switch (value) {
      'public_footpath' => publicFootpath,
      'public_bridleway' => publicBridleway,
      'byway_open_to_all_traffic' => byway,
      'restricted_byway' => restrictedByway,
      'public_cycleway' => publicCycleway,
      _ => null,
    };
  }

  bool isAllowedFor(ActivityType type) {
    return switch (this) {
      publicFootpath => type == ActivityType.walker,
      publicBridleway =>
        type == ActivityType.walker ||
            type == ActivityType.cyclist ||
            type == ActivityType.horseRider,
      byway => true,
      restrictedByway =>
        type == ActivityType.walker ||
            type == ActivityType.cyclist ||
            type == ActivityType.horseRider,
      publicCycleway => type == ActivityType.cyclist,
    };
  }

  /// Standard UK waymarker colours.
  Color get colour => switch (this) {
    publicFootpath => const Color(0xFFFFD700),
    publicBridleway => const Color(0xFF0055A4),
    byway => const Color(0xFFCC0000),
    restrictedByway => const Color(0xFF8B008B),
    publicCycleway => const Color(0xFF007849),
  };
}
