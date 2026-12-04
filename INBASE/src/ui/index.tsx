import { Ionicons } from '@expo/vector-icons';
import { onlineManager } from '@tanstack/react-query';
import { router } from 'expo-router';
import { useEffect, useSyncExternalStore, type ComponentProps, type ReactNode } from 'react';
import {
  ActivityIndicator, Pressable, RefreshControl, ScrollView, StyleSheet, Text, TextInput, View,
  type StyleProp, type TextInputProps, type TextProps, type ViewStyle,
} from 'react-native';
import Animated, { FadeInDown, FadeInUp, FadeOutUp } from 'react-native-reanimated';
import { useSafeAreaInsets } from 'react-native-safe-area-context';

import { useToast } from '@/lib/store';

import { MAX_WIDTH, radius, space, type, useTheme, type Theme, type Tone } from './theme';

export * from './theme';
export type IconName = ComponentProps<typeof Ionicons>['name'];

// ── 글자
type Variant = keyof typeof type;
type TxtColor = 'text' | 'textSub' | 'textMuted' | 'onPrimary' | 'good' | 'warn' | 'bad' | 'info';
export function Txt({ variant = 'body', color = 'text', style, ...rest }: TextProps & { variant?: Variant; color?: TxtColor }) {
  const t = useTheme();
  return <Text {...rest} style={[type[variant], { color: t[color] }, style]} />;
}

export function Icon({ name, size = 20, color }: { name: IconName; size?: number; color?: string }) {
  const t = useTheme();
  return <Ionicons name={name} size={size} color={color ?? t.text} />;
}

// ── 버튼
interface ButtonProps {
  label: string; onPress: () => void; kind?: 'primary' | 'secondary' | 'ghost' | 'danger';
  size?: 'md' | 'sm'; icon?: IconName; loading?: boolean; disabled?: boolean; style?: StyleProp<ViewStyle>;
}
export function Button({ label, onPress, kind = 'primary', size = 'md', icon, loading, disabled, style }: ButtonProps) {
  const t = useTheme();
  const off = disabled || loading;
  const bg = kind === 'primary' ? t.primary : kind === 'danger' ? t.bad : kind === 'secondary' ? t.surfaceAlt : 'transparent';
  const fg = kind === 'primary' ? t.onPrimary : kind === 'danger' ? '#FFFFFF' : t.text;
  return (
    <Pressable
      accessibilityRole="button" accessibilityLabel={label} accessibilityState={{ disabled: !!off, busy: !!loading }}
      onPress={onPress} disabled={off}
      style={({ pressed }) => [
        styles.button, size === 'sm' && styles.buttonSm, { backgroundColor: bg, opacity: off ? 0.45 : pressed ? 0.82 : 1 },
        kind === 'ghost' && { borderWidth: 1, borderColor: t.border }, style,
      ]}>
      {loading ? <ActivityIndicator color={fg} size="small" /> : (
        <>
          {icon ? <Ionicons name={icon} size={size === 'sm' ? 15 : 18} color={fg} /> : null}
          <Text style={[size === 'sm' ? type.label : type.bodyBold, { color: fg }]}>{label}</Text>
        </>
      )}
    </Pressable>
  );
}

export function IconButton({ name, onPress, label, badge, color }: { name: IconName; onPress: () => void; label: string; badge?: number; color?: string }) {
  const t = useTheme();
  return (
    <Pressable accessibilityRole="button" accessibilityLabel={label} onPress={onPress} hitSlop={8}
      style={({ pressed }) => [styles.iconButton, { opacity: pressed ? 0.6 : 1 }]}>
      <Ionicons name={name} size={23} color={color ?? t.text} />
      {badge ? (
        <View style={[styles.dot, { backgroundColor: t.bad }]}>
          <Text style={styles.dotText}>{badge > 9 ? '9+' : badge}</Text>
        </View>
      ) : null}
    </Pressable>
  );
}

// ── 카드·배지·칩
export function Card({ children, onPress, style, label }: { children: ReactNode; onPress?: () => void; style?: StyleProp<ViewStyle>; label?: string }) {
  const t = useTheme();
  const base = [styles.card, { backgroundColor: t.surface, borderColor: t.border }, style];
  if (!onPress) return <View style={base}>{children}</View>;
  return (
    <Pressable accessibilityRole="button" accessibilityLabel={label} onPress={onPress}
      style={({ pressed }) => [base, pressed && { opacity: 0.85, transform: [{ scale: 0.99 }] }]}>
      {children}
    </Pressable>
  );
}

export function toneColors(t: Theme, tone: Tone) {
  return { fg: t[tone], bg: t[`${tone}Soft`] };
}

export function Badge({ label, tone = 'muted', dot }: { label: string; tone?: Tone; dot?: boolean }) {
  const t = useTheme();
  const c = toneColors(t, tone);
  return (
    <View style={[styles.badge, { backgroundColor: c.bg }]}>
      {dot ? <View style={{ width: 6, height: 6, borderRadius: 3, backgroundColor: c.fg }} /> : null}
      <Text style={[type.caption, { color: tone === 'muted' ? t.textSub : c.fg, fontWeight: '700' }]}>{label}</Text>
    </View>
  );
}

export function Chip({ label, selected, onPress, icon }: { label: string; selected?: boolean; onPress: () => void; icon?: IconName }) {
  const t = useTheme();
  return (
    <Pressable accessibilityRole="button" accessibilityState={{ selected: !!selected }} accessibilityLabel={label} onPress={onPress}
      style={({ pressed }) => [styles.chip, {
        backgroundColor: selected ? t.primary : t.surface, borderColor: selected ? t.primary : t.border, opacity: pressed ? 0.8 : 1,
      }]}>
      {icon ? <Ionicons name={icon} size={14} color={selected ? t.onPrimary : t.textSub} /> : null}
      <Text style={[type.label, { color: selected ? t.onPrimary : t.textSub }]}>{label}</Text>
    </Pressable>
  );
}

export function ChipRow({ children }: { children: ReactNode }) {
  return (
    <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={{ gap: space.sm, paddingHorizontal: space.lg }}
      style={{ marginHorizontal: -space.lg, flexGrow: 0 }}>
      {children}
    </ScrollView>
  );
}

/** 큰 선택 버튼(제보 화면처럼 빠르게 고르는 곳) */
export function Choice({ label, selected, onPress, tone }: { label: string; selected: boolean; onPress: () => void; tone?: Tone }) {
  const t = useTheme();
  const c = tone ? toneColors(t, tone) : { fg: t.primary, bg: t.surfaceAlt };
  return (
    <Pressable accessibilityRole="button" accessibilityState={{ selected }} accessibilityLabel={label} onPress={onPress}
      style={({ pressed }) => [styles.choice, {
        backgroundColor: selected ? (tone ? c.bg : t.primary) : t.surface,
        borderColor: selected ? (tone ? c.fg : t.primary) : t.border, opacity: pressed ? 0.8 : 1,
      }]}>
      <Text style={[type.bodyBold, { color: selected ? (tone ? c.fg : t.onPrimary) : t.text }]}>{label}</Text>
    </Pressable>
  );
}

export function Segmented<T extends string>({ options, value, onChange }: { options: readonly (readonly [T, string])[]; value: T; onChange: (v: T) => void }) {
  const t = useTheme();
  return (
    <View style={[styles.segmented, { backgroundColor: t.surfaceAlt }]}>
      {options.map(([key, label]) => (
        <Pressable key={key} accessibilityRole="tab" accessibilityState={{ selected: key === value }} accessibilityLabel={label}
          onPress={() => onChange(key)} style={[styles.segment, key === value && { backgroundColor: t.surface }]}>
          <Text style={[type.label, { color: key === value ? t.text : t.textMuted }]}>{label}</Text>
        </Pressable>
      ))}
    </View>
  );
}

export function TeamTag({ name }: { name: string }) {
  const t = useTheme();
  if (!name) return null;
  return (
    <View style={[styles.teamTag, { backgroundColor: t.surfaceAlt }]}>
      <Text style={[type.caption, { color: t.textSub, fontWeight: '700' }]}>{name}</Text>
    </View>
  );
}

export function Avatar({ name, size = 36 }: { name: string; size?: number }) {
  const t = useTheme();
  return (
    <View style={{ width: size, height: size, borderRadius: size / 2, backgroundColor: t.navy, alignItems: 'center', justifyContent: 'center' }}>
      <Text style={{ color: '#FFFFFF', fontWeight: '700', fontSize: size * 0.42 }}>{(name || '?').slice(0, 1)}</Text>
    </View>
  );
}

export function SectionHeader({ title, action, onAction }: { title: string; action?: string; onAction?: () => void }) {
  return (
    <View style={styles.sectionHeader}>
      <Txt variant="heading" accessibilityRole="header">{title}</Txt>
      {action && onAction ? (
        <Pressable accessibilityRole="button" accessibilityLabel={`${title} ${action}`} onPress={onAction} hitSlop={10}>
          <Txt variant="label" color="textSub">{action}</Txt>
        </Pressable>
      ) : null}
    </View>
  );
}

export function Row({ children, style, gap = space.sm }: { children: ReactNode; style?: StyleProp<ViewStyle>; gap?: number }) {
  return <View style={[{ flexDirection: 'row', alignItems: 'center', gap }, style]}>{children}</View>;
}

export function Divider() {
  const t = useTheme();
  return <View style={{ height: StyleSheet.hairlineWidth, backgroundColor: t.border }} />;
}

/** 카드가 위로 살짝 올라오며 나타난다 */
export function Enter({ children, index = 0 }: { children: ReactNode; index?: number }) {
  return <Animated.View entering={FadeInDown.duration(240).delay(Math.min(index, 6) * 40)}>{children}</Animated.View>;
}

// ── 입력
export function Field({ label, error, style, ...rest }: TextInputProps & { label?: string; error?: string }) {
  const t = useTheme();
  return (
    <View style={{ gap: 6 }}>
      {label ? <Txt variant="label" color="textSub">{label}</Txt> : null}
      <TextInput accessibilityLabel={label ?? rest.placeholder} placeholderTextColor={t.textMuted} {...rest}
        style={[styles.input, type.body, { color: t.text, backgroundColor: t.surface, borderColor: error ? t.bad : t.border },
          rest.multiline && { minHeight: 120, textAlignVertical: 'top', paddingTop: 12 }, style]} />
      {error ? <Txt variant="caption" color="bad">{error}</Txt> : null}
    </View>
  );
}

// ── 상태 화면
export function Loading({ label = '불러오는 중' }: { label?: string }) {
  const t = useTheme();
  return (
    <View style={styles.state} accessibilityLabel={label}>
      <ActivityIndicator color={t.textMuted} />
    </View>
  );
}

export function Empty({ icon = 'file-tray-outline', title, body, action, onAction }: { icon?: IconName; title: string; body?: string; action?: string; onAction?: () => void }) {
  const t = useTheme();
  return (
    <View style={styles.state}>
      <Ionicons name={icon} size={30} color={t.textMuted} />
      <Txt variant="bodyBold" style={{ textAlign: 'center' }}>{title}</Txt>
      {body ? <Txt variant="label" color="textSub" style={{ textAlign: 'center', fontWeight: '400' }}>{body}</Txt> : null}
      {action && onAction ? <Button label={action} onPress={onAction} size="sm" kind="secondary" style={{ marginTop: 4 }} /> : null}
    </View>
  );
}

export function ErrorView({ message, onRetry }: { message: string; onRetry?: () => void }) {
  return <Empty icon="cloud-offline-outline" title="불러오지 못했어요" body={message} action={onRetry ? '다시 시도' : undefined} onAction={onRetry} />;
}

export function OfflineBanner() {
  const t = useTheme();
  const online = useSyncExternalStore(onlineManager.subscribe.bind(onlineManager), () => onlineManager.isOnline(), () => true);
  if (online) return null;
  return (
    <View style={{ backgroundColor: t.warnSoft, paddingVertical: 6, alignItems: 'center' }} accessibilityRole="alert">
      <Txt variant="caption" color="warn">인터넷 연결이 끊겼어요. 마지막으로 받은 정보를 보여 드려요.</Txt>
    </View>
  );
}

export function ToastHost() {
  const t = useTheme();
  const insets = useSafeAreaInsets();
  const { message, tone, hide } = useToast();
  useEffect(() => {
    if (!message) return;
    const timer = setTimeout(hide, 2600);
    return () => clearTimeout(timer);
  }, [message, hide]);
  if (!message) return null;
  return (
    <Animated.View entering={FadeInUp.duration(180)} exiting={FadeOutUp.duration(160)} pointerEvents="none"
      style={[styles.toast, { top: insets.top + 12 }]} accessibilityRole="alert">
      <View style={[styles.toastInner, { backgroundColor: tone === 'error' ? t.bad : t.navy }]}>
        <Ionicons name={tone === 'error' ? 'alert-circle' : 'checkmark-circle'} size={18} color="#FFFFFF" />
        <Text style={[type.label, { color: '#FFFFFF', flexShrink: 1 }]}>{message}</Text>
      </View>
    </Animated.View>
  );
}

// ── 화면 틀
interface ScreenProps {
  children: ReactNode; scroll?: boolean; refreshing?: boolean; onRefresh?: () => void;
  footer?: ReactNode; padded?: boolean; topInset?: boolean;
}
export function Screen({ children, scroll = true, refreshing, onRefresh, footer, padded = true, topInset = false }: ScreenProps) {
  const t = useTheme();
  const insets = useSafeAreaInsets();
  const inner = [styles.inner, padded && { padding: space.lg, gap: space.lg }];
  return (
    <View style={{ flex: 1, backgroundColor: t.bg, paddingTop: topInset ? insets.top : 0 }}>
      <OfflineBanner />
      {scroll ? (
        <ScrollView keyboardShouldPersistTaps="handled" contentContainerStyle={{ paddingBottom: space.xxl + (footer ? 0 : insets.bottom) }}
          refreshControl={onRefresh ? <RefreshControl refreshing={!!refreshing} onRefresh={onRefresh} tintColor={t.textMuted} /> : undefined}>
          <View style={inner}>{children}</View>
        </ScrollView>
      ) : <View style={[inner, { flex: 1 }]}>{children}</View>}
      {footer ? (
        <View style={[styles.footer, { backgroundColor: t.surface, borderTopColor: t.border, paddingBottom: Math.max(insets.bottom, space.md) }]}>
          <View style={styles.inner}>{footer}</View>
        </View>
      ) : null}
    </View>
  );
}

/** 탭 화면 상단 헤더 */
export function TabHeader({ title, right, subtitle, onSubtitle }: { title: string; right?: ReactNode; subtitle?: string; onSubtitle?: () => void }) {
  const t = useTheme();
  const insets = useSafeAreaInsets();
  return (
    <View style={{ backgroundColor: t.bg, paddingTop: insets.top + space.sm, paddingHorizontal: space.lg, paddingBottom: space.sm }}>
      <View style={[styles.inner, { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between' }]}>
        <View style={{ flexShrink: 1 }}>
          <Txt variant="title" accessibilityRole="header">{title}</Txt>
          {subtitle ? (
            <Pressable accessibilityRole="button" accessibilityLabel={`${subtitle}, 바꾸기`} onPress={onSubtitle} hitSlop={8}
              style={{ flexDirection: 'row', alignItems: 'center', gap: 2, marginTop: 2 }}>
              <Txt variant="label" color="textSub">{subtitle}</Txt>
              {onSubtitle ? <Ionicons name="chevron-down" size={14} color={t.textSub} /> : null}
            </Pressable>
          ) : null}
        </View>
        <Row gap={space.xs}>{right}</Row>
      </View>
    </View>
  );
}

/** 서버 설정이 없을 때의 안내. 가짜 데이터를 보여 주지 않는다. */
export function NotConfigured() {
  return (
    <Empty icon="construct-outline" title="서버 연결 설정이 필요해요"
      body={'EXPO_PUBLIC_SUPABASE_URL 과 EXPO_PUBLIC_SUPABASE_ANON_KEY 를 .env 에 넣고 앱을 다시 실행해 주세요. (docs/SETUP.md)'} />
  );
}

export function LoginPrompt({ body }: { body: string }) {
  return <Empty icon="person-circle-outline" title="로그인이 필요해요" body={body} action="로그인" onAction={() => router.push('/auth/sign-in')} />;
}

const styles = StyleSheet.create({
  inner: { width: '100%', maxWidth: MAX_WIDTH, alignSelf: 'center' },
  button: { minHeight: 50, borderRadius: radius.md, paddingHorizontal: space.xl, flexDirection: 'row', gap: 6, alignItems: 'center', justifyContent: 'center' },
  buttonSm: { minHeight: 36, paddingHorizontal: space.md, borderRadius: radius.sm },
  iconButton: { width: 40, height: 40, alignItems: 'center', justifyContent: 'center' },
  dot: { position: 'absolute', top: 3, right: 1, minWidth: 16, height: 16, borderRadius: 8, alignItems: 'center', justifyContent: 'center', paddingHorizontal: 3 },
  dotText: { color: '#FFFFFF', fontSize: 10, fontWeight: '800' },
  card: { borderRadius: radius.lg, borderWidth: StyleSheet.hairlineWidth, padding: space.lg, gap: space.sm },
  badge: { flexDirection: 'row', alignItems: 'center', gap: 5, paddingHorizontal: 8, paddingVertical: 3, borderRadius: radius.pill, alignSelf: 'flex-start' },
  chip: { flexDirection: 'row', alignItems: 'center', gap: 5, paddingHorizontal: 14, height: 36, borderRadius: radius.pill, borderWidth: 1 },
  choice: { flexGrow: 1, flexBasis: '30%', minHeight: 52, borderRadius: radius.md, borderWidth: 1.5, alignItems: 'center', justifyContent: 'center', paddingHorizontal: 8 },
  segmented: { flexDirection: 'row', borderRadius: radius.md, padding: 3 },
  segment: { flex: 1, height: 36, borderRadius: radius.sm + 1, alignItems: 'center', justifyContent: 'center' },
  teamTag: { paddingHorizontal: 6, paddingVertical: 2, borderRadius: 5 },
  sectionHeader: { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between' },
  input: { minHeight: 50, borderRadius: radius.md, borderWidth: 1, paddingHorizontal: 14 },
  state: { alignItems: 'center', justifyContent: 'center', gap: space.sm, paddingVertical: space.xxl + 8, paddingHorizontal: space.xl },
  toast: { position: 'absolute', left: 0, right: 0, alignItems: 'center', zIndex: 100, paddingHorizontal: space.lg },
  toastInner: { flexDirection: 'row', alignItems: 'center', gap: 8, paddingHorizontal: 16, paddingVertical: 12, borderRadius: radius.pill, maxWidth: 420 },
  footer: { borderTopWidth: StyleSheet.hairlineWidth, paddingTop: space.md, paddingHorizontal: space.lg },
});
