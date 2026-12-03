<?php

namespace App\Http\Requests;

use App\Models\LabOperation;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\Rule;

final class QueueLabOperationRequest extends FormRequest
{
    public function authorize(): bool
    {
        return $this->user()?->can('operate-lab') ?? false;
    }

    /** @return array<string, mixed> */
    public function rules(): array
    {
        $serverAction = in_array($this->input('action'), LabOperation::SERVER_ACTIONS, true);

        return [
            'action' => ['required', 'string', Rule::in(LabOperation::ACTIONS)],
            'target' => [Rule::requiredIf($serverAction), Rule::prohibitedIf(! $serverAction), 'nullable', 'string', Rule::in(LabOperation::SERVERS)],
            'current_password' => ['required', 'string', 'max:1024', 'current_password'],
        ];
    }
}
