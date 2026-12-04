import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { router } from 'expo-router';
import { useEffect, useMemo, useRef, useState } from 'react';
import { FlatList, KeyboardAvoidingView, Platform, Pressable, TextInput, View } from 'react-native';
import Animated, { FadeInDown } from 'react-native-reanimated';
import { useSafeAreaInsets } from 'react-native-safe-area-context';

import * as api from '@/lib/api';
import { useAuth, useRequireAuth } from '@/lib/auth';
import { confirm } from '@/lib/confirm';
import { errorMessage } from '@/lib/errors';
import { formatKst, useBlocks, useLookup } from '@/lib/hooks';
import { toast } from '@/lib/store';
import { supabase } from '@/lib/supabase';
import type { ChatMessage } from '@/lib/types';
import { Empty, ErrorView, Icon, Loading, radius, Row, space, TeamTag, Txt, type, useTheme } from '@/ui';

interface Props {
  roomId: string;
  /** 읽기 전용일 때 입력창 대신 보여 줄 안내 */
  readOnlyReason?: string | null;
  onCount?: (n: number) => void;
}

/** 실시간 채팅. 방 하나에 채널 하나만 열고, 화면을 나가면 닫는다. */
export function ChatView({ roomId, readOnlyReason, onCount }: Props) {
  const t = useTheme();
  const insets = useSafeAreaInsets();
  const { userId, isAdmin } = useAuth();
  const requireAuth = useRequireAuth();
  const blocks = useBlocks();
  const { teamName } = useLookup();
  const qc = useQueryClient();
  const key = useMemo(() => ['chat', roomId], [roomId]);
  const [text, setText] = useState('');
  const listRef = useRef<FlatList<ChatMessage>>(null);

  const query = useQuery({ queryKey: key, queryFn: () => api.getMessages(roomId) });

  useEffect(() => {
    const channel = supabase.channel(`chat:${roomId}`, { config: { presence: { key: userId ?? `guest-${Math.random().toString(36).slice(2)}` } } })
      .on('postgres_changes', { event: 'INSERT', schema: 'public', table: 'inbase_chat_messages', filter: `room_id=eq.${roomId}` },
        async (payload) => {
          const row = payload.new as ChatMessage;
          if (row.hidden) return;
          const author = await qc.fetchQuery({ queryKey: ['author', row.user_id], queryFn: () => api.getAuthor(row.user_id), staleTime: 600_000 }).catch(() => null);
          qc.setQueryData<ChatMessage[]>(key, (prev) => (prev ?? []).some((m) => m.id === row.id) ? prev : [...(prev ?? []), { ...row, author }]);
        })
      .on('postgres_changes', { event: 'DELETE', schema: 'public', table: 'inbase_chat_messages', filter: `room_id=eq.${roomId}` },
        (payload) => {
          const id = (payload.old as { id?: string }).id;
          if (id) qc.setQueryData<ChatMessage[]>(key, (prev) => (prev ?? []).filter((m) => m.id !== id));
        })
      .on('presence', { event: 'sync' }, () => onCount?.(Object.keys(channel.presenceState()).length))
      .subscribe((status) => { if (status === 'SUBSCRIBED') channel.track({ at: Date.now() }); });
    return () => { supabase.removeChannel(channel); };
    // onCount 는 매 렌더 새로 만들어질 수 있어 의존성에서 뺀다.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [roomId, userId, qc, key]);

  const send = useMutation({
    mutationFn: (content: string) => api.sendMessage(roomId, userId!, content),
    onSuccess: (row) => {
      qc.setQueryData<ChatMessage[]>(key, (prev) => (prev ?? []).some((m) => m.id === row.id) ? prev : [...(prev ?? []), row]);
    },
    onError: (e, content) => { setText(content); toast(errorMessage(e), 'error'); },
  });

  const messages = useMemo(() => (query.data ?? []).filter((m) => !blocks.has(m.user_id)), [query.data, blocks]);
  useEffect(() => {
    if (messages.length) requestAnimationFrame(() => listRef.current?.scrollToEnd({ animated: true }));
  }, [messages.length]);

  const submit = () => {
    const content = text.trim();
    if (!content || send.isPending) return;
    if (!requireAuth()) return;
    setText('');
    send.mutate(content);
  };

  const onLongPress = async (m: ChatMessage) => {
    if (!userId) return;
    if (m.user_id === userId || isAdmin) {
      if (await confirm('메시지 삭제', '이 메시지를 지울까요?', '삭제')) {
        try { await api.deleteMessage(m.id); qc.setQueryData<ChatMessage[]>(key, (prev) => (prev ?? []).filter((x) => x.id !== m.id)); }
        catch (e) { toast(errorMessage(e), 'error'); }
      }
    } else {
      router.push({ pathname: '/report', params: { type: 'chat_message', id: m.id, userId: m.user_id, name: m.author?.nickname ?? '' } });
    }
  };

  if (query.isLoading) return <Loading />;
  if (query.isError) return <ErrorView message={errorMessage(query.error)} onRetry={() => query.refetch()} />;

  return (
    <KeyboardAvoidingView style={{ flex: 1 }} behavior={Platform.OS === 'ios' ? 'padding' : undefined} keyboardVerticalOffset={90}>
      <FlatList
        ref={listRef} data={messages} keyExtractor={(m) => m.id}
        contentContainerStyle={{ padding: space.lg, gap: 10, flexGrow: 1 }}
        ListEmptyComponent={<Empty icon="chatbubbles-outline" title="아직 대화가 없어요" body="첫 메시지를 남겨 보세요." />}
        renderItem={({ item }) => {
          const mine = item.user_id === userId;
          return (
            <Animated.View entering={FadeInDown.duration(160)} style={{ alignItems: mine ? 'flex-end' : 'flex-start' }}>
              {!mine ? (
                <Row gap={5} style={{ marginBottom: 3 }}>
                  <Txt variant="caption" color="textSub" style={{ fontWeight: '700' }}>{item.author?.nickname ?? '알 수 없음'}</Txt>
                  <TeamTag name={teamName(item.author?.favorite_team_id)} />
                </Row>
              ) : null}
              <Row gap={6} style={{ flexDirection: mine ? 'row-reverse' : 'row', alignItems: 'flex-end', maxWidth: '86%' }}>
                <Pressable accessibilityRole="button" onLongPress={() => onLongPress(item)}
                  accessibilityLabel={`${mine ? '나' : item.author?.nickname ?? ''}: ${item.content}`}
                  accessibilityHint={mine ? '길게 눌러 삭제' : '길게 눌러 신고 또는 차단'}
                  style={{ backgroundColor: mine ? t.primary : t.surface, borderRadius: radius.lg, paddingHorizontal: 13, paddingVertical: 9,
                    borderWidth: mine ? 0 : 1, borderColor: t.border, flexShrink: 1 }}>
                  <Txt style={{ color: mine ? t.onPrimary : t.text }}>{item.content}</Txt>
                </Pressable>
                <Txt variant="caption" color="textMuted">{formatKst(item.created_at, false)}</Txt>
              </Row>
            </Animated.View>
          );
        }}
      />
      <View style={{ borderTopWidth: 1, borderTopColor: t.border, backgroundColor: t.surface, padding: space.sm, paddingBottom: Math.max(insets.bottom, space.sm) }}>
        {readOnlyReason ? (
          <Txt variant="label" color="textMuted" style={{ textAlign: 'center', paddingVertical: 10 }}>{readOnlyReason}</Txt>
        ) : (
          <Row>
            <TextInput
              accessibilityLabel="메시지 입력" value={text} onChangeText={setText} maxLength={300}
              placeholder={userId ? '메시지 보내기' : '로그인하고 대화에 참여하세요'} placeholderTextColor={t.textMuted}
              onSubmitEditing={submit} submitBehavior="submit" returnKeyType="send"
              style={[type.body, { flex: 1, minHeight: 44, backgroundColor: t.surfaceAlt, borderRadius: radius.pill, paddingHorizontal: 16, color: t.text }]} />
            <Pressable accessibilityRole="button" accessibilityLabel="보내기" onPress={submit} disabled={!text.trim()}
              style={{ width: 44, height: 44, borderRadius: 22, backgroundColor: text.trim() ? t.primary : t.surfaceAlt, alignItems: 'center', justifyContent: 'center' }}>
              <Icon name="arrow-up" size={20} color={text.trim() ? t.onPrimary : t.textMuted} />
            </Pressable>
          </Row>
        )}
      </View>
    </KeyboardAvoidingView>
  );
}
