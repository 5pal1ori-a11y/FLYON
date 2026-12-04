import AsyncStorage from '@react-native-async-storage/async-storage';
import { create } from 'zustand';
import { createJSONStorage, persist } from 'zustand/middleware';

interface AppStore {
  /** 현장 탭에서 보고 있는 구장 */
  stadiumId: string | null;
  setStadium: (id: string) => void;
}

export const useAppStore = create<AppStore>()(
  persist(
    (set) => ({ stadiumId: null, setStadium: (id) => set({ stadiumId: id }) }),
    { name: 'inbase-app', storage: createJSONStorage(() => AsyncStorage) },
  ),
);

interface ToastStore { message: string | null; tone: 'ok' | 'error'; show: (message: string, tone?: 'ok' | 'error') => void; hide: () => void }
export const useToast = create<ToastStore>((set) => ({
  message: null, tone: 'ok',
  show: (message, tone = 'ok') => set({ message, tone }),
  hide: () => set({ message: null }),
}));
export const toast = (message: string, tone: 'ok' | 'error' = 'ok') => useToast.getState().show(message, tone);
