export type FacilityType = 'food' | 'restroom' | 'gate' | 'shop' | 'convenience' | 'parking';
export type GameStatus = 'scheduled' | 'live' | 'final' | 'canceled' | 'postponed' | 'suspended';
export type PostType = 'free' | 'game' | 'review' | 'photo' | 'question' | 'cheer' | 'info';
export type FieldReportType = 'crowd' | 'closed' | 'soldout' | 'entry' | 'parking' | 'etc';
export type ReportTarget = 'post' | 'comment' | 'chat_message' | 'field_report' | 'wait_report' | 'meetup' | 'user';

export interface Team { id: string; name: string; short_name: string; logo_url: string | null; home_stadium_id: string | null; sort_order: number }
export interface Stadium {
  id: string; name: string; address: string; latitude: number | null; longitude: number | null;
  photo_url: string | null; map_image_url: string | null; data_verified: boolean; is_active: boolean;
}
export interface Profile {
  id: string; nickname: string; profile_image: string | null; favorite_team_id: string | null;
  role: 'user' | 'admin'; status: 'active' | 'restricted' | 'suspended'; points: number; valid_reports: number;
  trust_score: number; ranking_public: boolean; created_at: string;
}
export type Author = Pick<Profile, 'id' | 'nickname' | 'favorite_team_id'>;
export interface Facility {
  id: string; stadium_id: string; name: string; type: FacilityType; section: string | null; floor: string | null;
  latitude: number | null; longitude: number | null; map_x: number | null; map_y: number | null;
  operating_status: 'open' | 'closed'; is_active: boolean; is_sample: boolean;
}
export interface WaitSnapshot {
  facility_id: string; stadium_id: string; estimated_wait: number | null; crowd_level: number | null;
  report_count: number; confidence: number; last_report_at: string | null; updated_at: string;
}
export interface WaitHistory { id: number; facility_id: string; estimated_wait: number | null; report_count: number; confidence: number; recorded_at: string }
export interface Game {
  id: string; home_team_id: string; away_team_id: string; stadium_id: string; scheduled_at: string;
  status: GameStatus; home_score: number | null; away_score: number | null; data_source: string; updated_at: string;
}
export interface FieldReport {
  id: string; stadium_id: string; facility_id: string | null; user_id: string; type: FieldReportType; content: string;
  helpful_count: number; hidden: boolean; created_at: string; author: Author | null; facility: { name: string } | null;
}
export interface Post {
  id: string; user_id: string; team_id: string; type: PostType; title: string; content: string;
  like_count: number; comment_count: number; hidden: boolean; created_at: string; updated_at: string; author: Author | null;
}
export interface Comment {
  id: string; post_id: string; user_id: string; parent_id: string | null; content: string; hidden: boolean;
  created_at: string; author: Author | null;
}
export interface ChatMessage { id: string; room_id: string; user_id: string; content: string; hidden: boolean; created_at: string; author?: Author | null }
export interface Meetup {
  id: string; user_id: string; game_id: string; team_id: string | null; title: string; description: string;
  seat_zone: string | null; purpose: string | null; max_members: number; status: 'open' | 'full' | 'closed';
  created_at: string; author: Author | null; game: Game | null;
}
export interface MeetupMember {
  id: string; meetup_id: string; user_id: string; message: string | null;
  status: 'pending' | 'accepted' | 'rejected' | 'canceled'; created_at: string; author: Author | null;
}
export interface Notification { id: string; type: string; title: string; body: string; link: string | null; is_read: boolean; created_at: string }
export interface VisitRecord {
  id: string; user_id: string; game_id: string | null; stadium_id: string; team_id: string | null; review: string | null;
  visited_at: string; visibility: 'public' | 'private'; created_at: string; game: Game | null;
}
export interface PointsRow { id: string; amount: number; reason: string; created_at: string }
export interface Notice { id: string; stadium_id: string | null; title: string; body: string; is_published: boolean; created_at: string }
export interface AbuseReport {
  id: string; reporter_id: string; target_type: ReportTarget; target_id: string; reason: string; detail: string | null;
  status: 'open' | 'resolved' | 'dismissed'; created_at: string;
}
export interface RankingRow { user_id: string; nickname: string; favorite_team_id: string | null; report_count: number }
