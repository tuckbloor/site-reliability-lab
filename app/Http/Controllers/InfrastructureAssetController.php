<?php

namespace App\Http\Controllers;

use App\Http\Requests\SaveInfrastructureAssetRequest;
use App\Models\InfrastructureAsset;
use App\Models\User;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Inertia\Inertia;
use Inertia\Response;

class InfrastructureAssetController extends Controller
{
    public function index(Request $request): Response
    {
        /** @var User $user */
        $user = $request->user();

        return Inertia::render('Inventory', [
            'assets' => $user->infrastructureAssets()
                ->orderByDesc('id')
                ->paginate(15, ['id', 'name', 'kind', 'environment', 'location', 'listener_port', 'backends']),
            'kinds' => InfrastructureAsset::KINDS,
            'environments' => InfrastructureAsset::ENVIRONMENTS,
        ]);
    }

    public function store(SaveInfrastructureAssetRequest $request): RedirectResponse
    {
        /** @var User $user */
        $user = $request->user();

        $user->infrastructureAssets()->create($request->validated());

        return to_route('inventory.index');
    }

    public function update(SaveInfrastructureAssetRequest $request, int $asset): RedirectResponse
    {
        /** @var User $user */
        $user = $request->user();

        $user->infrastructureAssets()->findOrFail($asset)->update($request->validated());

        return to_route('inventory.index');
    }

    public function destroy(Request $request, int $asset): RedirectResponse
    {
        /** @var User $user */
        $user = $request->user();

        $user->infrastructureAssets()->findOrFail($asset)->delete();

        return to_route('inventory.index');
    }
}
