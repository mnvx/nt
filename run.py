"""Команды для make: python3 run.py start|install|map|bench [--city имя], python3 run.py city имя место. Сам выбирает, что нужно для Mac, Linux и Windows.
Незнакомые аргументы передаёт игре."""
import hashlib, json, os, platform, re, shutil, subprocess, sys, urllib.request, zipfile

ROOT = os.path.dirname(os.path.abspath(__file__))
WINDOWS, MAC = os.name == 'nt', sys.platform == 'darwin'
URL = 'https://github.com/godotengine/godot/releases/download/4.8-stable/'
ARM = platform.machine().lower() in ('arm64', 'aarch64')
# Система, процессор ARM: архив, что запускать после распаковки, контрольная сумма
BUILDS = {
    ('mac', True): ('Godot_v4.8-stable_macos.arm64.zip', 'Godot.app/Contents/MacOS/Godot', '3df1db4f3b3ecfaf9d759166e3129881a3cf88e3c2ad9190cbd6d7831c42826aa13aa468e71d83c27368c6fabd0f5689b6902ce3ce350e60a04ac081ae8991b5'),
    ('mac', False): ('Godot_v4.8-stable_macos.x86_64.zip', 'Godot.app/Contents/MacOS/Godot', '17bfb243272f764d2b29e3748f102ea9a4115b8f2dd40d88b951415b996d158b70dd79f9df3236bab06084ae06123e5374b098a4f84e6b070904f17c9e9eb5f8'),
    ('linux', True): ('Godot_v4.8-stable_linux.arm64.zip', 'Godot_v4.8-stable_linux.arm64', 'c137be7214ece88592209cb92d9b6e23c841941a2ddd919469232cff6acd284d9122cdec958bc791277da62b0520d828c370894601cbffc087054bcfa90a289c'),
    ('linux', False): ('Godot_v4.8-stable_linux.x86_64.zip', 'Godot_v4.8-stable_linux.x86_64', '3b56f9fe8f0ea24c9af9ed820d6f7897664aef4aa0fba5fa8cfc2ed6022782bba1a7a1ca69b940e680b0e942b3e154c651db1609c9eb9c96f31f2fad8352193b'),
    ('windows', True): ('Godot_v4.8-stable_windows_arm64.exe.zip', 'Godot_v4.8-stable_windows_arm64.exe', '70659cf711e03018328042e3f615d29d7b3bdac0077c482dac47c00057eec0d2e52a5c213f0b3e53edf79223b969ae0897ead6e2d4b35585ba2ec8c74bb88afc'),
    ('windows', False): ('Godot_v4.8-stable_win64.exe.zip', 'Godot_v4.8-stable_win64.exe', '77434f7784af1cdec189904028a8ba1fe491c101d95eed480f9fe09d960eb33c06bd1115b03f5ad70a644315973b869296eb1cc9b8be45940b0acce4a0dd9b7a'),
}
ARCHIVE, BINARY, SHA = BUILDS['windows' if WINDOWS else 'mac' if MAC else 'linux', ARM]
ENGINE = os.path.join(ROOT, 'engine')
GODOT = os.path.join(ENGINE, *BINARY.split('/'))
GAME = os.path.join(ROOT, 'game')
VENV = os.path.join(ROOT, '.venv')
PYTHON = os.path.join(VENV, *(('Scripts', 'python.exe') if WINDOWS else ('bin', 'python')))

def say(text): print(text, flush=True)
def stop(text): raise SystemExit(text)
def suffix(city): return '' if city == 'moscow' else '-' + city
def map_file(city): return os.path.join(GAME, 'data', city, 'tiles', 'horizon.far')      # сборка карты пишет его последним

def engine():
    """Скачивает и распаковывает Godot. Что уже готово, пропускает."""
    if os.path.exists(GODOT): return
    archive = os.path.join(ENGINE, ARCHIVE)
    if not os.path.exists(archive):
        say('Скачиваю Godot, около 70 МБ...')
        part = archive + '.part'
        if shutil.which('curl'):
            if subprocess.call(['curl', '-fL', '--retry', '3', '-o', part, URL + ARCHIVE]): stop('Godot не скачался, проверь интернет и попробуй ещё раз')
        else:
            try: urllib.request.urlretrieve(URL + ARCHIVE, part)
            except OSError as e: stop('Godot не скачался: %s' % e)
        with open(part, 'rb') as f: good = hashlib.sha512(f.read()).hexdigest() == SHA
        if not good: os.remove(part); stop('Архив Godot повреждён, попробуй ещё раз')
        os.replace(part, archive)
    say('Распаковываю Godot...')
    new = os.path.join(ENGINE, 'unpack'); shutil.rmtree(new, ignore_errors=True); os.makedirs(new)      # на место встаёт только целиком
    if MAC:                                    # обычная распаковка теряет права и ссылки внутри .app
        if subprocess.call(['ditto', '-xk', archive, new]): stop('Godot не распаковался')
    else:
        with zipfile.ZipFile(archive) as z: z.extractall(new)
        os.chmod(os.path.join(new, *BINARY.split('/')), 0o755)
    top = BINARY.split('/')[0]; shutil.rmtree(os.path.join(ENGINE, top), ignore_errors=True)
    os.replace(os.path.join(new, top), os.path.join(ENGINE, top)); shutil.rmtree(new, ignore_errors=True)

def build_map(city):
    """Ставит библиотеки в .venv, скачивает данные и собирает карту."""
    need, ready = os.path.join(ROOT, 'proto', 'requirements.txt'), os.path.join(VENV, 'ready')
    if not os.path.exists(PYTHON) or not os.path.exists(ready) or os.path.getmtime(ready) < os.path.getmtime(need):
        if sys.version_info < (3, 10): stop('Нужен Python 3.10 или новее' + (': brew install python' if MAC else ''))
        if subprocess.call([sys.executable, '-m', 'venv', VENV]): stop('Не получилось создать .venv' + ('' if MAC or WINDOWS else '. На Debian и Ubuntu помогает: sudo apt install python3-venv'))
        if subprocess.call([PYTHON, '-m', 'pip', 'install', '-q', '-r', need]): stop('Библиотеки для карты не установились')
        open(ready, 'w').close()
    env = dict(os.environ, PYTHONUTF8='1')     # иначе Windows читает файлы не в той кодировке
    for text, script in (('Скачиваю данные карты...', 'fetch.py'), ('Собираю карту, несколько минут...', 'world.py')):
        say(text)
        if subprocess.call([PYTHON, '-W', 'ignore', os.path.join(ROOT, 'proto', script), '--city', city], env=env): stop('Не получилось: proto/' + script)

def new_city(name, place, km):
    """Любое место мира: находит его, скачивает данные и собирает карту. Прерванную работу продолжает."""
    if not re.fullmatch(r'[a-z][a-z0-9_-]*', name): stop('Имя пиши маленькими латинскими буквами, например: make city NAME=difc PLACE="Dubai, DIFC district"')
    file = os.path.join(GAME, 'cities', name + '.json')
    if os.path.exists(file):
        with open(file, encoding='utf-8') as f: old = json.load(f)
        if place and old.get('place', place) != place: stop('Имя %s уже занято, это место: %s. Возьми другое имя' % (name, old['place']))
        if os.path.exists(map_file(name)): say('Город уже готов. Запуск: make start' + suffix(name)); return
        say('Продолжаю с того места, где остановились: ' + old['name'])
    else:
        if not place: stop('Напиши, какое место: make city NAME=%s PLACE="Dubai, DIFC district"' % name)
        if not re.fullmatch(r'[1-5](\.\d+)?', km) or float(km) > 5: stop('KM: радиус карты в километрах, от 1 до 5')
        say('Ищу место...')
        if subprocess.call([sys.executable, os.path.join(ROOT, 'proto', 'newcity.py'), name, place, km], env=dict(os.environ, PYTHONUTF8='1')): stop('Карта не готова')
    engine()
    build_map(name)
    say('Готово. Запуск: make start-' + name)

def prepare():
    """Готовит текстуры в первый раз и после любых изменений в коде, моделях или картинках."""
    ready = os.path.join(GAME, '.godot', 'ready')
    if os.path.exists(ready):
        last = os.path.getmtime(ready); fresh = False
        for folder, dirs, files in os.walk(GAME):
            if folder == GAME: dirs[:] = [d for d in dirs if d not in ('.godot', 'data')]
            fresh = fresh or any(os.path.getmtime(os.path.join(folder, f)) > last for f in files if not f.endswith(('.log', '.import', '.uid')))
        if not fresh: return
    say('Готовлю файлы, около минуты...')
    with open(os.path.join(GAME, 'import.log'), 'w') as log: code = subprocess.call([GODOT, '--headless', '--path', GAME, '--import'], stdout=log, stderr=log)
    if code: stop('Файлы не подготовились, подробности: game/import.log')
    open(ready, 'w').close()

def start(city, extra):
    menu = city == 'moscow' and not extra      # make start начинает с меню, make start-<город> сразу в городе
    ready = [f[:-5] for f in os.listdir(os.path.join(GAME, 'cities')) if f.endswith('.json') and os.path.exists(map_file(f[:-5]))]
    if city not in ready and not (menu and ready): stop('Сначала выполни: make install' + suffix(city))
    engine()
    prepare()
    say('Запускаю. Первые секунды может подтормаживать.')
    with open(os.path.join(GAME, 'run.log'), 'w') as log: code = subprocess.call([GODOT, '--path', GAME, '--', '--city=' + city] + (['--menu'] if menu else extra), stdout=log, stderr=log)
    if code: stop('Игра закрылась с ошибкой, подробности: game/run.log')

def main():
    if hasattr(sys.stdout, 'reconfigure'): sys.stdout.reconfigure(encoding='utf-8'); sys.stderr.reconfigure(encoding='utf-8')
    args = sys.argv[1:]; command = args.pop(0) if args else ''; city = 'moscow'; extra = []
    if command == 'city':                      # имя и место приходят из make через переменные, так в них можно любые знаки
        new_city(args[0] if args else os.environ.get('NAME', ''), ' '.join(args[1:]) or os.environ.get('PLACE', ''), os.environ.get('KM') or '5'); return
    while args:
        a = args.pop(0)
        if a == '--city' and args: city = args.pop(0)
        elif a.startswith('--city='): city = a[7:]
        else: extra.append(a)
    if not os.path.exists(os.path.join(GAME, 'cities', city + '.json')): stop('Нет такого города: ' + city)
    if command == 'start': start(city, extra)
    elif command == 'install':
        engine()
        if not os.path.exists(map_file(city)): build_map(city)
        say('Готово. Запуск: make start' + suffix(city))
    elif command == 'map': build_map(city)
    elif command == 'bench':
        say('Замер, около двух с половиной минут. Клавиатуру и мышь не трогай.')
        start(city, ['--bench'] + extra)
        with open(os.path.join(GAME, 'bench.log'), encoding='utf-8') as f: say(f.read())
    else: stop(__doc__)

if __name__ == '__main__':
    try: main()
    except KeyboardInterrupt: stop('')
