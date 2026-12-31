import { ErrorCode } from '../../common/error-code';
import {
  BadRequestException,
  Body,
  Controller,
  Get,
  Injectable,
  Module,
  Post,
  Query,
  Req,
  Res,
  UnauthorizedException,
  ForbiddenException,
  ServiceUnavailableException,
  UseGuards,
  CanActivate,
  ExecutionContext,
  HttpCode,
} from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import {
  ApiBearerAuth,
  ApiOkResponse,
  ApiProperty,
  ApiPropertyOptional,
  ApiTags,
  ApiUnauthorizedResponse,
  ApiForbiddenResponse,
} from '@nestjs/swagger';
import { createClient } from '@supabase/supabase-js';
import { Type } from 'class-transformer';
import {
  IsEmail,
  IsInt,
  IsOptional,
  IsString,
  Max,
  MaxLength,
  Min,
  MinLength,
} from 'class-validator';
import type { Request, Response } from 'express';
import { DatabaseModule } from '../../database/database.module';
import { DatabaseService } from '../../database/database.service';

type Role = 'owner' | 'waiter' | 'cashier' | 'kitchen';
type Staff = {
  id: string;
  fullName: string;
  email: string;
  phone: string | null;
  status: string;
  roles: Role[];
};
type StaffRequest = Request & { staff: Staff };

class LoginDto {
  @ApiProperty({ example: 'owner@seed.restoflow.test' })
  @IsEmail()
  @MaxLength(254)
  email!: string;
  @ApiProperty({ format: 'password' })
  @IsString()
  @MinLength(1)
  @MaxLength(1024)
  password!: string;
}

class TablesQuery {
  @ApiPropertyOptional({ type: Number, minimum: 1, default: 1 })
  @IsOptional()
  @Type(() => Number)
  @IsInt()
  @Min(1)
  page = 1;
  @ApiPropertyOptional({ type: Number, minimum: 1, maximum: 100, default: 20 })
  @IsOptional()
  @Type(() => Number)
  @IsInt()
  @Min(1)
  @Max(100)
  limit = 20;
  @ApiPropertyOptional()
  @IsOptional()
  @IsString()
  @MaxLength(100)
  area?: string;
  @ApiPropertyOptional({
    enum: ['available', 'occupied', 'awaiting_payment', 'cleaning'],
  })
  @IsOptional()
  @IsString()
  state?: string;
}

@Injectable()
class StaffAuthService {
  constructor(
    private readonly config: ConfigService,
    private readonly db: DatabaseService,
  ) {}

  private supabase() {
    const url = this.config.get<string>('SUPABASE_URL');
    const key = this.config.get<string>('SUPABASE_ANON_KEY');
    if (!url || !key) throw new ServiceUnavailableException();
    return createClient(url, key, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
  }

  async profile(id: string, email: string): Promise<Staff> {
    const result = await this.db.query<{
      id: string;
      full_name: string;
      phone: string | null;
      status: string;
      roles: Role[];
    }>(
      `SELECT p.id, p.full_name, p.phone, p.status, COALESCE(array_agg(r.role) FILTER (WHERE r.role IS NOT NULL), '{}') AS roles
       FROM app.profiles p LEFT JOIN app.staff_roles r ON r.profile_id = p.id WHERE p.id = $1 GROUP BY p.id`,
      [id],
    );
    const p = result.rows[0];
    if (!p || !p.roles.length)
      throw new ForbiddenException({
        code: ErrorCode.FORBIDDEN,
        message: 'Không có quyền truy cập',
      });
    if (p.status !== 'active')
      throw new ForbiddenException({
        code: ErrorCode.AUTH_ACCOUNT_INACTIVE,
        message: 'Tài khoản không hoạt động',
      });
    return {
      id: p.id,
      fullName: p.full_name,
      phone: p.phone,
      status: p.status,
      roles: p.roles,
      email,
    };
  }

  async login(email: string, password: string) {
    const { data, error } = await this.supabase().auth.signInWithPassword({
      email,
      password,
    });
    if (error && (!error.status || error.status >= 500))
      throw new ServiceUnavailableException();
    if (error || !data.session || !data.user)
      throw new UnauthorizedException({
        code: ErrorCode.AUTH_INVALID_CREDENTIALS,
        message: 'Thông tin đăng nhập không hợp lệ',
      });
    const profile = await this.profile(data.user.id, data.user.email ?? email);
    return { profile, session: data.session };
  }

  async verify(token: string) {
    const { data, error } = await this.supabase().auth.getUser(token);
    if (
      error &&
      typeof error === 'object' &&
      'status' in error &&
      (!error.status || Number(error.status) >= 500)
    )
      throw new ServiceUnavailableException();
    if (error || !data.user)
      throw new UnauthorizedException({
        code: ErrorCode.AUTH_REQUIRED,
        message: 'Yêu cầu đăng nhập',
      });
    return this.profile(data.user.id, data.user.email ?? '');
  }
}

@Injectable()
class StaffGuard implements CanActivate {
  constructor(private readonly auth: StaffAuthService) {}
  async canActivate(context: ExecutionContext) {
    const req = context.switchToHttp().getRequest<StaffRequest>();
    const match = /^Bearer\s+(\S+)$/i.exec(req.headers.authorization ?? '');
    if (!match)
      throw new UnauthorizedException({
        code: ErrorCode.AUTH_REQUIRED,
        message: 'Yêu cầu đăng nhập',
      });
    req.staff = await this.auth.verify(match[1]);
    return true;
  }
}

@ApiTags('auth')
@Controller('v1/auth')
class StaffController {
  constructor(
    private readonly auth: StaffAuthService,
    private readonly config: ConfigService,
  ) {}
  @Post('login')
  @HttpCode(200)
  @ApiOkResponse({
    description: 'StaffAuth envelope; refresh token trong cookie HttpOnly.',
  })
  @ApiUnauthorizedResponse({ description: ErrorCode.AUTH_INVALID_CREDENTIALS })
  @ApiForbiddenResponse({ description: 'AUTH_ACCOUNT_INACTIVE hoặc FORBIDDEN' })
  async login(
    @Body() body: LoginDto,
    @Res({ passthrough: true }) res: Response,
  ) {
    const { profile, session } = await this.auth.login(
      body.email,
      body.password,
    );
    res.status(200);
    res.cookie('refreshToken', session.refresh_token, {
      httpOnly: true,
      secure: this.config.get('NODE_ENV') === 'production',
      sameSite: 'lax',
      path: '/api/v1/auth',
    });
    return {
      accessToken: session.access_token,
      expiresAt: new Date((session.expires_at ?? 0) * 1000).toISOString(),
      profile,
    };
  }
  @ApiBearerAuth()
  @ApiOkResponse({ description: 'Staff profile envelope.' })
  @ApiUnauthorizedResponse({ description: ErrorCode.AUTH_REQUIRED })
  @UseGuards(StaffGuard)
  @Get('me')
  me(@Req() req: StaffRequest) {
    return req.staff;
  }
}

@ApiTags('tables')
@ApiBearerAuth()
@UseGuards(StaffGuard)
@Controller('v1/tables')
class TablesController {
  constructor(private readonly db: DatabaseService) {}
  @Get()
  @ApiOkResponse({ description: 'Page<Table> envelope.' })
  @ApiUnauthorizedResponse({ description: ErrorCode.AUTH_REQUIRED })
  @ApiForbiddenResponse({ description: 'FORBIDDEN hoặc AUTH_ACCOUNT_INACTIVE' })
  async list(@Req() req: StaffRequest, @Query() query: TablesQuery) {
    if (
      !req.staff.roles.some((role) =>
        ['owner', 'waiter', 'cashier'].includes(role),
      )
    )
      throw new ForbiddenException({
        code: ErrorCode.FORBIDDEN,
        message: 'Không có quyền truy cập',
      });
    if (
      query.state &&
      !['available', 'occupied', 'awaiting_payment', 'cleaning'].includes(
        query.state,
      )
    )
      throw new BadRequestException({
        code: ErrorCode.VALIDATION_ERROR,
        message: 'Dữ liệu không hợp lệ',
        details: {
          fields: [{ field: 'state', reason: 'Trạng thái không hợp lệ' }],
        },
      });
    const values = [query.area ?? null, query.state ?? null];
    const where =
      'WHERE ($1::text IS NULL OR t.area = $1) AND ($2::text IS NULL OR t.status = $2)';
    const count = await this.db.query<{ total: string }>(
      `SELECT count(*) AS total FROM app.tables t ${where}`,
      values,
    );
    const rows = await this.db.query<{
      id: string;
      code: string;
      area: string | null;
      capacity: number;
      is_active: boolean;
      status: string;
      current_session_id: string | null;
    }>(
      `SELECT t.id, t.code, t.area, t.capacity, t.is_active, t.status,
       (SELECT s.id FROM app.table_sessions s WHERE s.table_id=t.id AND s.status IN ('active','checkout','review') LIMIT 1) AS current_session_id
       FROM app.tables t ${where} ORDER BY t.code LIMIT $3 OFFSET $4`,
      [...values, query.limit, (query.page - 1) * query.limit],
    );
    return {
      items: rows.rows.map((t) => ({
        id: t.id,
        code: t.code,
        area: t.area,
        capacity: t.capacity,
        active: t.is_active,
        state: t.status,
        currentSessionId: t.current_session_id,
      })),
      page: query.page,
      limit: query.limit,
      total: Number(count.rows[0].total),
    };
  }
}

@Module({
  imports: [DatabaseModule],
  controllers: [StaffController, TablesController],
  providers: [StaffAuthService, StaffGuard],
})
export class SetupApiModule {}
