import { ERROR_MESSAGES_VI, ErrorCode } from './error-code';
import {
  ArgumentsHost,
  CallHandler,
  Catch,
  ExceptionFilter,
  ExecutionContext,
  HttpException,
  Injectable,
  NestInterceptor,
} from '@nestjs/common';
import { randomUUID } from 'node:crypto';
import type { Request, Response } from 'express';
import { map, type Observable } from 'rxjs';

export type ApiRequest = Request & { requestId: string };

export function requestIdMiddleware(
  req: ApiRequest,
  res: Response,
  next: () => void,
) {
  const id = req.header('X-Request-Id');
  req.requestId =
    id &&
    /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(
      id,
    )
      ? id
      : randomUUID();
  res.setHeader('X-Request-Id', req.requestId);
  next();
}

@Injectable()
export class ResponseEnvelope implements NestInterceptor {
  intercept(context: ExecutionContext, next: CallHandler): Observable<unknown> {
    const req = context.switchToHttp().getRequest<ApiRequest>();
    if (req.path.startsWith('/api/health')) return next.handle();
    return next.handle().pipe(
      map((data: unknown) => ({
        success: true,
        data: data ?? null,
        message: 'Thành công',
        requestId: req.requestId,
      })),
    );
  }
}

@Catch()
export class ApiExceptionFilter implements ExceptionFilter {
  catch(error: unknown, host: ArgumentsHost) {
    const http = host.switchToHttp();
    const req = http.getRequest<ApiRequest>();
    const res = http.getResponse<Response>();
    const status = error instanceof HttpException ? error.getStatus() : 500;
    const data = error instanceof HttpException ? error.getResponse() : null;
    const body =
      typeof data === 'object' && data !== null
        ? (data as Record<string, unknown>)
        : {};
    const fallback: Record<number, string> = {
      400: ErrorCode.VALIDATION_ERROR,
      401: ErrorCode.AUTH_REQUIRED,
      403: ErrorCode.FORBIDDEN,
      404: ErrorCode.RESOURCE_NOT_FOUND,
      503: ErrorCode.SERVICE_UNAVAILABLE,
    };
    const code =
      typeof body.code === 'string'
        ? body.code
        : (fallback[status] ?? ErrorCode.INTERNAL_ERROR);
    const defaultMessage =
      ERROR_MESSAGES_VI[code as ErrorCode] ?? 'Không thể thực hiện thao tác.';
    const message =
      status < 500 &&
      typeof body.code === 'string' &&
      typeof body.message === 'string'
        ? body.message
        : defaultMessage;
    res.status(status).json({
      success: false,
      statusCode: status,
      code,
      message,
      details: body.details ?? null,
      requestId: req.requestId,
    });
  }
}
