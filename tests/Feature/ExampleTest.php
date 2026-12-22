<?php

namespace Tests\Feature;

use Botble\Installer\Http\Middleware\RedirectIfNotInstalledMiddleware;
use Tests\TestCase;

class ExampleTest extends TestCase
{
    public function test_uninstalled_application_redirects_to_installer(): void
    {
        $this->partialMock(RedirectIfNotInstalledMiddleware::class)
            ->shouldReceive('alreadyInstalled')
            ->once()
            ->andReturn(false);

        $this->get('/')->assertRedirect(route('installers.welcome'));
    }
}
