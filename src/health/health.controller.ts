import {
  Controller,
  Get,
  ServiceUnavailableException,
} from '@nestjs/common';
import { DatabaseService } from '../database/database.service';

@Controller('health')
export class HealthController {
  constructor(
    private readonly databaseService: DatabaseService,
  ) {}

  @Get()
  checkHealth() {
    return {
      status: 'ok',
      message: 'Backend is running',
    };
  }

  @Get('database')
  async checkDatabase() {
    try {
      const data =
        await this.databaseService.checkConnection();

      return {
        status: 'ok',
        message: 'Connected to Supabase',
        data,
      };
    } catch(error) {
        console.error('Database connection error:', error);
        throw new ServiceUnavailableException(
        'Database connection failed',
      );
    }
  }
}