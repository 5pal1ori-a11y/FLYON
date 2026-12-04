import { z } from 'zod';

export const signInSchema = z.object({
  email: z.string().trim().email('이메일 주소를 확인해 주세요'),
  password: z.string().min(8, '비밀번호는 8자 이상이에요'),
});
export const signUpSchema = signInSchema.extend({
  agree: z.literal(true, { error: '약관에 동의해야 가입할 수 있어요' }),
  age: z.literal(true, { error: '만 14세 이상만 가입할 수 있어요' }),
});
export const nicknameSchema = z.string().trim().regex(/^[0-9A-Za-z가-힣_]{2,12}$/, '한글·영문·숫자 2~12자로 정해 주세요');

export const postSchema = z.object({
  title: z.string().trim().min(2, '제목은 2자 이상 적어 주세요').max(60, '제목은 60자까지예요'),
  content: z.string().trim().min(1, '내용을 적어 주세요').max(3000, '내용은 3,000자까지예요'),
});
export const meetupSchema = z.object({
  title: z.string().trim().min(2, '제목은 2자 이상 적어 주세요').max(40, '제목은 40자까지예요'),
  description: z.string().trim().min(1, '소개를 적어 주세요').max(500, '소개는 500자까지예요'),
  seat_zone: z.string().trim().max(30, '30자까지예요'),
  purpose: z.string().trim().max(30, '30자까지예요'),
});
export type SignInForm = z.infer<typeof signInSchema>;
export type PostForm = z.infer<typeof postSchema>;
export type MeetupForm = z.infer<typeof meetupSchema>;
