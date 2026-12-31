/* eslint-disable @typescript-eslint/no-unsafe-member-access, @typescript-eslint/require-await */
import {
  INestApplication,
  ValidationPipe,
  BadRequestException,
} from '@nestjs/common';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import type { App } from 'supertest/types';
import { AppModule } from '../../app.module';
import { DatabaseService } from '../../database/database.service';
import {
  ApiExceptionFilter,
  requestIdMiddleware,
  ResponseEnvelope,
} from '../../common/api-envelope';

let role = 'owner';
let profileStatus = 'active';
jest.mock('@nestjs/config', () => {
  const { Global, Module } =
    jest.requireActual<typeof import('@nestjs/common')>('@nestjs/common');
  class ConfigService {
    get(key: string) {
      return process.env[key];
    }
  }
  class ConfigModule {
    static forRoot() {
      return {
        module: ConfigModule,
        providers: [ConfigService],
        exports: [ConfigService],
      };
    }
  }
  Global()(ConfigModule);
  Module({})(ConfigModule);
  return { ConfigService, ConfigModule };
});
jest.mock('@supabase/supabase-js', () => ({
  createClient: () => ({
    auth: {
      getUser: async (token: string) =>
        token === 'valid'
          ? {
              data: { user: { id: 'user-id', email: 'test@example.test' } },
              error: null,
            }
          : { data: { user: null }, error: true },
      signInWithPassword: async () => ({
        data: {
          user: { id: 'user-id', email: 'test@example.test' },
          session: {
            access_token: 'valid',
            refresh_token: 'refresh',
            expires_at: 2000000000,
          },
        },
        error: null,
      }),
    },
  }),
}));

describe('setup API', () => {
  let app: INestApplication<App>;
  beforeAll(async () => {
    process.env.SUPABASE_URL = 'https://example.test';
    process.env.SUPABASE_ANON_KEY = 'test';
    const module = await Test.createTestingModule({ imports: [AppModule] })
      .overrideProvider(DatabaseService)
      .useValue({
        query: async (sql: string) => {
          if (sql.includes('app.profiles'))
            return {
              rows: [
                {
                  id: 'user-id',
                  full_name: 'Test',
                  phone: null,
                  status: profileStatus,
                  roles: [role],
                },
              ],
            };
          if (sql.includes('count(*)')) return { rows: [{ total: '1' }] };
          return {
            rows: [
              {
                id: 'table-id',
                code: 'T01',
                area: null,
                capacity: 4,
                is_active: true,
                status: 'available',
                current_session_id: null,
              },
            ],
          };
        },
        checkConnection: async () => ({ current_time: 'test' }),
      })
      .compile();
    app = module.createNestApplication();
    app.use(requestIdMiddleware);
    app.setGlobalPrefix('api');
    app.useGlobalPipes(
      new ValidationPipe({
        whitelist: true,
        forbidNonWhitelisted: true,
        transform: true,
        exceptionFactory: () =>
          new BadRequestException({
            code: 'VALIDATION_ERROR',
            message: 'Dữ liệu không hợp lệ',
          }),
      }),
    );
    app.useGlobalFilters(new ApiExceptionFilter());
    app.useGlobalInterceptors(new ResponseEnvelope());
    await app.init();
  });
  afterAll(async () => {
    await app.close();
  });
  afterEach(() => {
    role = 'owner';
    profileStatus = 'active';
  });

  it('rejects a missing token without leaking data', async () => {
    const res = await request(app.getHttpServer()).get('/api/v1/tables');
    expect(res.status).toBe(401);
    expect(res.body.code).toBe('AUTH_REQUIRED');
    expect(res.body.requestId).toBe(res.headers['x-request-id']);
  });
  it('rejects kitchen access to tables', async () => {
    role = 'kitchen';
    const res = await request(app.getHttpServer())
      .get('/api/v1/tables')
      .set('Authorization', 'Bearer valid');
    expect(res.status).toBe(403);
    expect(res.body.code).toBe('FORBIDDEN');
  });
  it('rejects inactive staff', async () => {
    profileStatus = 'inactive';
    const res = await request(app.getHttpServer())
      .get('/api/v1/auth/me')
      .set('Authorization', 'Bearer valid');
    expect(res.status).toBe(403);
    expect(res.body.code).toBe('AUTH_ACCOUNT_INACTIVE');
  });
  it('returns paginated tables for an authorized user', async () => {
    const res = await request(app.getHttpServer())
      .get('/api/v1/tables?page=1&limit=10')
      .set('Authorization', 'Bearer valid');
    expect(res.status).toBe(200);
    expect(res.body.data).toMatchObject({
      total: 1,
      page: 1,
      limit: 10,
      items: [{ code: 'T01', currentSessionId: null }],
    });
  });
  it('validates login and returns auth envelope with an HTTP-only cookie', async () => {
    const invalid = await request(app.getHttpServer())
      .post('/api/v1/auth/login')
      .send({ email: 'bad', password: '' });
    expect(invalid.status).toBe(400);
    expect(invalid.body.code).toBe('VALIDATION_ERROR');
    const res = await request(app.getHttpServer())
      .post('/api/v1/auth/login')
      .send({ email: 'test@example.test', password: 'test' });
    expect(res.status).toBe(200);
    expect(res.body.data.profile.roles).toEqual(['owner']);
    expect(String(res.headers['set-cookie'])).toContain('HttpOnly');
    expect(JSON.stringify(res.body)).not.toContain('refresh');
  });
});
