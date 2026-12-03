<?php

namespace App\Http\Requests;

use App\Models\InfrastructureAsset;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\Rule;

class SaveInfrastructureAssetRequest extends FormRequest
{
    protected function prepareForValidation(): void
    {
        if ($this->input('kind') !== 'load balancer') {
            $this->merge(['listener_port' => null, 'backends' => null]);
        }
    }

    /** @return array<string, mixed> */
    public function rules(): array
    {
        return [
            'name' => ['required', 'string', 'max:120'],
            'kind' => ['required', Rule::in(InfrastructureAsset::KINDS)],
            'environment' => ['required', Rule::in(InfrastructureAsset::ENVIRONMENTS)],
            'location' => ['nullable', 'string', 'max:255'],
            'listener_port' => ['required_if:kind,load balancer', 'nullable', 'integer', 'between:1,65535'],
            'backends' => ['required_if:kind,load balancer', 'nullable', 'array', 'list', 'min:1', 'max:20'],
            'backends.*' => ['required', 'string', 'max:255', 'url:http,https', 'distinct'],
        ];
    }
}
