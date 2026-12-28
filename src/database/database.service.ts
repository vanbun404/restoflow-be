import {
  Injectable,
  OnModuleDestroy,
} from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { Pool } from 'pg';

@Injectable()
export class DatabaseService implements OnModuleDestroy {
  private readonly pool: Pool;

  constructor(private readonly configService: ConfigService) {
    const connectionString = this.configService
      .getOrThrow<string>('DATABASE_URL');

    this.pool = new Pool({
      connectionString,
      ssl: {
        rejectUnauthorized: true,
      },
      max: 5,
      connectionTimeoutMillis: 5000,
    });

    this.pool.on('error', () => {
      console.error('Database connection error');
    });
  }

  async checkConnection() {
    const result = await this.pool.query(
      'SELECT NOW() AS current_time',
    );

    return result.rows[0];
  }

  async onModuleDestroy() {
    await this.pool.end();
  }
}