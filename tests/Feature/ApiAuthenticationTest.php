<?php

use App\Models\User;

test('the user API rejects unauthenticated requests', function () {
    $this->getJson(route('api.user'))->assertUnauthorized();
});

test('a valid Sanctum token authenticates the user API', function () {
    $user = User::factory()->create();
    $token = $user->createToken('test');

    $this->withToken($token->plainTextToken)->getJson(route('api.user'))
        ->assertOk()
        ->assertExactJson(['id' => $user->id, 'name' => $user->name, 'email' => $user->email]);

    $token->accessToken->delete();
    auth()->forgetGuards();

    $this->getJson(route('api.user'))->assertUnauthorized();
});
