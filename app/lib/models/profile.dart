/// Certifications that unlock set-asides.
enum Cert { smallBusiness, wosb, edwosb, vosb, sdvosb, eightA, hubzone }

extension CertLabel on Cert {
  String get label => switch (this) {
        Cert.smallBusiness => 'Small business',
        Cert.wosb => 'Women-owned (WOSB)',
        Cert.edwosb => 'Economically disadvantaged WOSB',
        Cert.vosb => 'Veteran-owned',
        Cert.sdvosb => 'Service-disabled veteran-owned',
        Cert.eightA => '8(a)',
        Cert.hubzone => 'HUBZone',
      };

  String get short => switch (this) {
        Cert.smallBusiness => 'small business',
        Cert.wosb => 'women-owned',
        Cert.edwosb => 'EDWOSB',
        Cert.vosb => 'veteran-owned',
        Cert.sdvosb => 'SDVOSB',
        Cert.eightA => '8(a)',
        Cert.hubzone => 'HUBZone',
      };
}

/// What a set-aside requires, read from the notice's set-aside text by code.
/// Null means anyone can bid (no set-aside, or one we treat as open).
Set<Cert>? setAsideNeeds(String setAside) {
  final s = setAside.toLowerCase();
  if (s.isEmpty || s.contains('no set aside') || s.contains('no set-aside') || s.contains('full and open')) return null;
  if (s.contains('partial')) return null; // part of the work stays open
  if (s.contains('local area')) return null;
  if (s.contains('edwosb') || s.contains('economically disadvantaged')) return {Cert.edwosb};
  if (s.contains('wosb') || s.contains('women')) return {Cert.wosb, Cert.edwosb};
  if (s.contains('sdvosb') || s.contains('service-disabled') || s.contains('service disabled')) return {Cert.sdvosb};
  if (s.contains('vosb') || s.contains('veteran')) return {Cert.vosb, Cert.sdvosb};
  if (s.contains('8(a)') || s.contains('8a ')) return {Cert.eightA};
  if (s.contains('hubzone')) return {Cert.hubzone};
  if (s.contains('indian') || s.contains('isbee') || s.contains('iee')) return const {}; // not offered in Set up
  if (s.contains('small business') || s.contains('total small')) return {Cert.smallBusiness};
  return null;
}

/// True when this business may bid on a notice with [setAside].
bool canBid(String setAside, Set<Cert> certs) {
  final needs = setAsideNeeds(setAside);
  if (needs == null) return true;
  if (needs.isEmpty) return false;
  // Every socioeconomic set-aside is also a small-business set-aside.
  final small = certs.contains(Cert.smallBusiness) || certs.any((c) => c != Cert.smallBusiness);
  if (needs.contains(Cert.smallBusiness)) return small;
  return needs.any(certs.contains);
}

/// The business, as entered in Set up. Stored on the device only.
class Profile {
  const Profile({
    this.name = '',
    this.business = '',
    this.lines = const {},
    this.city = '',
    this.state = '',
    this.lat,
    this.lon,
    this.radiusMi = 50,
    this.certs = const {},
    this.largestJobUsd = 0,
    this.setupDone = false,
  });

  /// The owner's first name (Fun greets her).
  final String name;
  final String business;

  /// Categories the business does.
  final Set<String> lines;
  final String city;
  final String state;
  final double? lat;
  final double? lon;
  final int radiusMi;
  final Set<Cert> certs;
  final int largestJobUsd;
  final bool setupDone;

  bool get hasPlace => lat != null && lon != null;
  String get place => [city, state].where((e) => e.isNotEmpty).join(', ');

  /// The demo persona from docs/PRODUCT.md.
  static const example = Profile(
    name: 'Maria',
    business: "Maria's Clean Co.",
    lines: {'Custodial'},
    city: 'San Antonio',
    state: 'TX',
    lat: 29.4632,
    lon: -98.5238,
    radiusMi: 50,
    certs: {Cert.smallBusiness, Cert.wosb},
    largestJobUsd: 300000,
  );

  Profile copyWith({
    String? name,
    String? business,
    Set<String>? lines,
    String? city,
    String? state,
    double? lat,
    double? lon,
    bool clearPlace = false,
    int? radiusMi,
    Set<Cert>? certs,
    int? largestJobUsd,
    bool? setupDone,
  }) =>
      Profile(
        name: name ?? this.name,
        business: business ?? this.business,
        lines: lines ?? this.lines,
        city: city ?? this.city,
        state: state ?? this.state,
        lat: clearPlace ? null : (lat ?? this.lat),
        lon: clearPlace ? null : (lon ?? this.lon),
        radiusMi: radiusMi ?? this.radiusMi,
        certs: certs ?? this.certs,
        largestJobUsd: largestJobUsd ?? this.largestJobUsd,
        setupDone: setupDone ?? this.setupDone,
      );

  Map<String, dynamic> toJson() => {
        'v': 1,
        'name': name,
        'business': business,
        'lines': lines.toList()..sort(),
        'city': city,
        'state': state,
        'lat': lat,
        'lon': lon,
        'radius_mi': radiusMi,
        'certs': certs.map((c) => c.name).toList()..sort(),
        'largest_job_usd': largestJobUsd,
        'setup_done': setupDone,
      };

  /// Tolerant: a missing or odd field falls back to its default.
  factory Profile.fromJson(Map<String, dynamic> j) {
    double? d(Object? v) => v is num ? v.toDouble() : null;
    final certNames = {for (final c in Cert.values) c.name: c};
    final radius = j['radius_mi'] is num ? (j['radius_mi'] as num).toInt() : 50;
    return Profile(
      name: (j['name'] ?? '').toString(),
      business: (j['business'] ?? '').toString(),
      lines: {for (final l in (j['lines'] is List ? j['lines'] as List : const [])) l.toString()},
      city: (j['city'] ?? '').toString(),
      state: (j['state'] ?? '').toString(),
      lat: d(j['lat']),
      lon: d(j['lon']),
      radiusMi: radius.clamp(5, 500),
      certs: {
        for (final c in (j['certs'] is List ? j['certs'] as List : const []))
          if (certNames[c.toString()] != null) certNames[c.toString()]!,
      },
      largestJobUsd: j['largest_job_usd'] is num ? (j['largest_job_usd'] as num).toInt() : 0,
      setupDone: j['setup_done'] == true,
    );
  }

  /// One line for the Settings card: "Custodial · women-owned small business · 50 mi · largest job $300K a year".
  String get summaryLine {
    final parts = <String>[
      if (lines.isNotEmpty) (lines.toList()..sort()).join(', '),
      if (certs.isNotEmpty)
        [
          ...certs.where((c) => c != Cert.smallBusiness).map((c) => c.short),
          if (certs.contains(Cert.smallBusiness)) 'small business',
        ].join(' '),
      '$radiusMi mi',
      if (largestJobUsd > 0) 'largest job ${usdShort(largestJobUsd.toDouble())} a year',
    ];
    return parts.join(' · ');
  }

  /// What Ember gets about the business when writing a brief or an answer.
  /// The profile for Ember. The location goes in only when it's on the map, and the
  /// distance to a notice's place of work is computed by the app ([milesToWork]),
  /// so Ember never has to estimate one.
  String toPromptText({double? milesToWork}) {
    final b = StringBuffer();
    b.writeln('Business: ${business.isEmpty ? 'a small business' : business}');
    if (hasPlace && place.isNotEmpty) b.writeln('Location: $place; will travel up to $radiusMi miles');
    if (milesToWork != null) b.writeln('Distance to this notice\'s place of work: about ${milesToWork.round()} miles (computed by the app)');
    if (lines.isNotEmpty) b.writeln('Lines of work: ${(lines.toList()..sort()).join(', ')}');
    b.writeln('Certifications: ${certs.isEmpty ? 'none listed' : certs.map((c) => c.label).join(', ')}');
    if (largestJobUsd > 0) b.writeln('Largest current job: about ${usdShort(largestJobUsd.toDouble())} a year');
    b.writeln('Has never won a federal contract.');
    return b.toString().trim();
  }
}

/// $300K, $1.2M, $950.
String usdShort(double v) {
  if (v >= 1e9) return '\$${_trim(v / 1e9)}B';
  if (v >= 1e6) return '\$${_trim(v / 1e6)}M';
  if (v >= 1e3) return '\$${_trim(v / 1e3)}K';
  return '\$${v.round()}';
}

String _trim(double v) {
  final s = v >= 100 ? v.round().toString() : v.toStringAsFixed(1);
  return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
}
