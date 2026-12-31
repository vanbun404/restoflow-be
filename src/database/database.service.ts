import { Injectable, OnModuleDestroy } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { Pool, type QueryResultRow } from 'pg';
import { readFileSync } from 'fs';
import { join } from 'path';

@Injectable()
export class DatabaseService implements OnModuleDestroy {
  private readonly pool: Pool;

  constructor(private readonly configService: ConfigService) {
    const connectionString =
      this.configService.getOrThrow<string>('DATABASE_URL');

    this.pool = new Pool({
      connectionString,

      ssl: {
        rejectUnauthorized: true,
        ca: readFileSync(
          join(process.cwd(), 'certs', 'prod-ca-2021.crt'),
          'utf8',
        ),
      },

      max: 5,
      connectionTimeoutMillis: 5000,
    });

    this.pool.on('error', () => {
      console.error('Database connection error');
    });
  }

  async checkConnection() {
    const result = await this.pool.query<{ current_time: Date }>(
      'SELECT NOW() AS current_time',
    );

    return result.rows[0];
  }

  async query<T extends QueryResultRow>(sql: string, values: unknown[] = []) {
    return this.pool.query<T>(sql, values);
  }

  async onModuleDestroy() {
    await this.pool.end();
  }
}
