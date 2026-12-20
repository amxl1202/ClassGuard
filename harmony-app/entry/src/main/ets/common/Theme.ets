export class Theme {
  // 背景与容器
  static readonly bg: string = '#0B1220';
  static readonly surface: string = '#131C2E';
  static readonly card: string = '#131C2E';
  static readonly surfaceElevated: string = '#1A2740';
  static readonly surfaceInput: string = '#0F1828';
  static readonly track: string = '#1E293B';

  // 主色与强调色
  static readonly primary: string = '#2E90FA';
  static readonly primaryDeep: string = '#0A2A5E';
  static readonly accent: string = '#22D3EE';

  // 状态色
  static readonly success: string = '#34D399';
  static readonly danger: string = '#F87171';
  static readonly dangerAlt: string = '#FF7A45';
  static readonly warning: string = '#FBBF24';

  // 文字
  static readonly textPrimary: string = '#E6EDF7';
  static readonly textSecondary: string = '#94A3B8';
  static readonly textTertiary: string = '#64748B';

  // 描边与分隔
  static readonly cardBorder: string = '#1E293B';
  static readonly divider: string = '#1E293B';

  // 半透明状态底（chip/徽标）
  static readonly primaryBg: string = 'rgba(46,144,250,0.14)';
  static readonly accentBg: string = 'rgba(34,211,238,0.12)';
  static readonly successBg: string = 'rgba(52,211,153,0.14)';
  static readonly dangerBg: string = 'rgba(248,113,113,0.14)';
  static readonly warningBg: string = 'rgba(251,191,36,0.14)';
  static readonly mutedBg: string = 'rgba(148,163,184,0.14)';
  static readonly maskBg: string = 'rgba(0,0,0,0.70)';

  // 圆角
  static readonly cardRadius: number = 16;
  static readonly smallRadius: number = 12;
  static readonly btnRadius: number = 12;

  // 间距
  static readonly spacingXs: number = 8;
  static readonly spacingSm: number = 12;
  static readonly spacingMd: number = 16;
  static readonly spacingLg: number = 24;

  // 字号
  static readonly titleSize: number = 20;
  static readonly subSize: number = 15;
  static readonly bodySize: number = 13;
  static readonly labelSize: number = 12;
  static readonly captionSize: number = 11;
  static readonly statSize: number = 22;
  static readonly bigSize: number = 40;

  // 布局
  static readonly pagePadding: number = 16;
  static readonly btnHeight: number = 44;
}
