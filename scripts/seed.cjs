const { readFileSync } = require('node:fs');
const { resolve } = require('node:path');
const { loadEnvFile } = require('node:process');
const { Client } = require('pg');

async function main() {
  const root = resolve(__dirname, '..');
  const args = process.argv.slice(2);
  if (
    args.length > 1 ||
    (args.length === 1 && args[0] !== '--test-constraints')
  ) {
    throw new Error('Tham số không hợp lệ.');
  }
  const testingConstraints = args[0] === '--test-constraints';
  try {
    loadEnvFile(resolve(root, '.env'));
  } catch (error) {
    if (error.code !== 'ENOENT') throw error;
  }

  const databaseUrl = process.env.DATABASE_URL;
  if (!databaseUrl)
    throw new Error(
      'DATABASE_URL chưa được cấu hình trong .env hoặc môi trường.',
    );

  const url = new URL(databaseUrl);
  const sslMode = url.searchParams.get('sslmode');
  if (sslMode && !['require', 'verify-ca', 'verify-full'].includes(sslMode)) {
    throw new Error('DATABASE_URL phải sử dụng TLS với xác minh chứng chỉ.');
  }
  for (const key of [
    'sslcert',
    'sslkey',
    'sslrootcert',
    'sslpassword',
    'ssl',
  ]) {
    if (url.searchParams.has(key)) {
      throw new Error(
        `Xóa tham số ${key} khỏi DATABASE_URL để dùng cấu hình TLS của dự án.`,
      );
    }
  }
  url.searchParams.delete('sslmode');

  const client = new Client({
    connectionString: url.toString(),
    ssl: {
      rejectUnauthorized: true,
      ca: readFileSync(resolve(root, 'certs/prod-ca-2021.crt'), 'utf8'),
    },
    connectionTimeoutMillis: 5000,
  });

  try {
    const sql = readFileSync(
      resolve(
        root,
        testingConstraints
          ? 'supabase/tests/seed_constraints.sql'
          : 'supabase/seed.sql',
      ),
      'utf8',
    );
    if (testingConstraints) {
      client.on('notice', (notice) => console.log(notice.message));
    }
    await client.connect();
    await client.query(sql);
    console.log(
      testingConstraints
        ? 'Đã kiểm tra constraints; mọi thay đổi đã rollback.'
        : 'Đã chạy seed thành công.',
    );
  } finally {
    await client.end();
  }
}

main().catch((error) => {
  console.error('Không chạy được seed:', error.code || 'ERROR');
  if (error.code === 'P0001' || !error.code) console.error(error.message);
  process.exitCode = 1;
});
