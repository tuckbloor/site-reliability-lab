<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('lab_operations', function (Blueprint $table): void {
            $table->string('comment', 160)->nullable();
            $table->char('commit_sha', 40)->nullable();
            $table->unsignedBigInteger('github_run_id')->nullable();
        });
    }

    public function down(): void
    {
        Schema::table('lab_operations', function (Blueprint $table): void {
            $table->dropColumn(['comment', 'commit_sha', 'github_run_id']);
        });
    }
};
