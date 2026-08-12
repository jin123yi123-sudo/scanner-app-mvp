enum ScanFilterType {
  original,
  colorScan,
  grayscale,
  blackWhite,
  enhance;

  static ScanFilterType fromCode(String? code) {
    return switch (code) {
      'colorScan' => ScanFilterType.colorScan,
      'grayscale' => ScanFilterType.grayscale,
      'blackWhite' => ScanFilterType.blackWhite,
      'enhance' => ScanFilterType.enhance,
      _ => ScanFilterType.original,
    };
  }

  String get code {
    return switch (this) {
      ScanFilterType.original => 'original',
      ScanFilterType.colorScan => 'colorScan',
      ScanFilterType.grayscale => 'grayscale',
      ScanFilterType.blackWhite => 'blackWhite',
      ScanFilterType.enhance => 'enhance',
    };
  }

  String get label {
    return switch (this) {
      ScanFilterType.original => '原图',
      ScanFilterType.colorScan => '彩色扫描',
      ScanFilterType.grayscale => '灰度',
      ScanFilterType.blackWhite => '黑白',
      ScanFilterType.enhance => '增强',
    };
  }
}
