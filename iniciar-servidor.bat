@echo off
echo A iniciar servidor local em http://localhost:3000
start http://localhost:3000
npx http-server . -p 3000 --cors
pause
