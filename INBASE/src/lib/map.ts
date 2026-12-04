import type { Stadium } from './types';

/**
 * 지도 서비스 계층. 지도 공급자를 바꿀 때 이 파일만 고친다.
 * 지금은 키 없이 쓸 수 있는 "외부 지도 앱/웹으로 연결"만 제공한다.
 * 앱 안에 지도를 그리려면 카카오맵/네이버 지도 SDK 키가 필요하다(docs/SETUP.md).
 */
export interface MapProvider {
  name: string;
  /** 장소 보기 링크 */
  placeUrl(stadium: Stadium): string;
  /** 길찾기 링크. 좌표가 확인된 구장만 좌표로 연결하고, 아니면 이름 검색으로 연결한다. */
  directionsUrl(stadium: Stadium): string;
}

const hasCoords = (s: Stadium) => s.latitude != null && s.longitude != null && s.data_verified;

export const kakaoMap: MapProvider = {
  name: '카카오맵',
  placeUrl: (s) => hasCoords(s)
    ? `https://map.kakao.com/link/map/${encodeURIComponent(s.name)},${s.latitude},${s.longitude}`
    : `https://map.kakao.com/link/search/${encodeURIComponent(s.name)}`,
  directionsUrl: (s) => hasCoords(s)
    ? `https://map.kakao.com/link/to/${encodeURIComponent(s.name)},${s.latitude},${s.longitude}`
    : `https://map.kakao.com/link/search/${encodeURIComponent(s.name)}`,
};

export const naverMap: MapProvider = {
  name: '네이버 지도',
  placeUrl: (s) => `https://map.naver.com/p/search/${encodeURIComponent(s.name)}`,
  directionsUrl: (s) => `https://map.naver.com/p/search/${encodeURIComponent(s.name)}`,
};

export const mapProvider: MapProvider = kakaoMap;
