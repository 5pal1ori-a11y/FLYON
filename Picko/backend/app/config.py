from functools import lru_cache

from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    environment: str = "development"
    brand_name: str = "Picko"

    database_url: str = "postgresql+asyncpg://picko:picko@localhost:5432/picko"
    redis_url: str = ""

    jwt_secret: str = "change-me"
    access_token_minutes: int = 30
    refresh_token_days: int = 60

    admin_email: str = ""
    admin_password: str = ""

    apple_bundle_id: str = "com.flight.flyon"
    apple_team_id: str = ""
    apple_key_id: str = ""
    apple_private_key: str = ""

    apns_key_id: str = ""
    apns_team_id: str = ""
    apns_private_key: str = ""
    apns_use_sandbox: bool = True


    coupang_access_key: str = ""
    coupang_secret_key: str = ""
    coupang_sub_id: str = ""
    # 애드픽 비즈 제휴몰 통합 검색. 검색할 몰 이름(애드픽 제휴몰 목록의 이름과 같아야 한다)
    adpick_key: str = ""
    # 서버에서 애드픽을 직접 부를 수 없을 때 거쳐 가는 주소(배포한 Worker 의 /__adpick)와 그 인증 값. 설정하면 키 대신 이 경로를 쓴다
    adpick_proxy_url: str = ""
    adpick_proxy_token: str = ""
    adpick_malls: str = "11번가,SSG,하이마트 쇼핑몰,GS SHOP"  # 앞에서부터 4곳까지 쓴다(이마트몰 상품은 SSG 검색에 함께 나온다)
    adpick_calls_per_minute: int = 12
    coupang_api_base_path: str = "/v2/providers/affiliate_open_api/apis/openapi/v1"

    enable_mock_provider: bool = False
    cors_origins: str = ""

    @property
    def is_production(self) -> bool:
        return self.environment.lower() == "production"

    @property
    def mock_allowed(self) -> bool:
        """Mock 공급처는 운영 환경에서 어떤 설정으로도 켜지지 않는다."""
        return self.enable_mock_provider and not self.is_production

    def validate_for_production(self) -> None:
        if self.is_production and (self.jwt_secret == "change-me" or len(self.jwt_secret) < 32):
            raise RuntimeError("production 에서는 JWT_SECRET 을 32자 이상의 무작위 값으로 설정해야 합니다.")


@lru_cache
def get_settings() -> Settings:
    return Settings()
