<?php

namespace Tests\Feature;

use Botble\Api\Facades\ApiHelper;
use Tests\TestCase;

class HealthCheckTest extends TestCase
{
    public function test_health_endpoint_returns_ok_without_an_api_key(): void
    {
        config(['app.release_id' => 'test-release']);
        ApiHelper::shouldReceive('enabled')->andReturn(true);
        ApiHelper::shouldReceive('hasApiKey')->andReturn(true);

        $this->getJson('/api/healthz')
            ->assertOk()
            ->assertHeader('X-Backend-Release', 'test-release')
            ->assertExactJson(['status' => 'ok']);
    }

    public function test_health_endpoint_reports_when_the_api_is_disabled(): void
    {
        ApiHelper::shouldReceive('enabled')->andReturn(false);
        ApiHelper::shouldReceive('hasApiKey')->andReturn(true);

        $this->getJson('/api/healthz')->assertServiceUnavailable();
    }

    public function test_health_endpoint_works_without_a_release_id(): void
    {
        config(['app.release_id' => null]);
        ApiHelper::shouldReceive('enabled')->andReturn(true);
        ApiHelper::shouldReceive('hasApiKey')->andReturn(true);

        $this->getJson('/api/healthz')
            ->assertOk()
            ->assertHeaderMissing('X-Backend-Release')
            ->assertExactJson(['status' => 'ok']);
    }

    public function test_other_api_routes_still_require_the_configured_api_key(): void
    {
        ApiHelper::shouldReceive('enabled')->andReturn(true);
        ApiHelper::shouldReceive('hasApiKey')->andReturn(true);
        ApiHelper::shouldReceive('getApiKey')->andReturn('test-api-key');

        $this->getJson('/api/v1/products')->assertUnauthorized();
    }
}
