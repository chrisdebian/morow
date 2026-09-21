import 'package:morow/councildata/council_authority.dart';
import 'package:morow/councildata/council_way.dart';

/// Kept as an abstract interface for test injection via mocktail; a typedef
/// function would not be mockable.
abstract interface class CouncilAuthorityRepository {
  /// Returns `null` on request failure, distinct from an empty list -
  /// matching `CouncilWayRepository.fetchNearby`'s convention for this same
  /// optional, supplementary data source.
  Future<List<CouncilAuthority>?> fetchAuthorities();

  /// Every `council_ways` row for one authority - the actual region-download
  /// payload. Returns `null` on request failure or an unknown authority.
  Future<List<CouncilWay>?> fetchByAuthority(String council);
}
