class MapConfig {
  // --- KEYS (Saved for later) ---
  static const String mapplsKey = "uvptfhcrugyczfmnenydzxxdkokryrmijotl";

  // --- URL OPTIONS ---
  static const String mapplsUrl =
      "https://mt1.mapmyindia.com/advancedmaps/v1/$mapplsKey/still_map/{z}/{x}/{y}.png";
  static const String openStreetMapUrl =
      "https://tile.openstreetmap.org/{z}/{x}/{y}.png";

  // --- ACTIVE MAP SOURCE: OPEN STREET MAP ---
  // We are using OSM now for instant real-life testing.
  static const String activeStyleUrl = openStreetMapUrl;

  // --- HEADERS ---
  // We keep this defined so your Dashboard files don't show errors.
  // OpenStreetMap ignores this, so it's safe to leave it here.
  static const Map<String, String> mapplsHeaders = {
    'Referer': 'http://localhost',
  };
}
