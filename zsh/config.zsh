#####################################################################
### preflight config validation #####################################
#####################################################################

[[ ${__SCWRYPT} -eq 1 ]] && return 0  # avoid config reload if already active

# Apparently MacOS puts ALL of the homebrew stuff inside of a top level git repository
# with bizarre git ignores; so:
#  - USE the git root if it's a manual install...
#  - UNLESS that git root is just the $(brew --prefix)
__SCWRYPTS_ROOT="$(cd -- "${0:a:h}"; git rev-parse --show-toplevel 2>/dev/null | grep -v "^$(brew --prefix 2>/dev/null)$")"

[ ${__SCWRYPTS_ROOT} ] && [ -d "${__SCWRYPTS_ROOT}" ] \
	|| __SCWRYPTS_ROOT="$(echo "${0:a:h}" | sed -n 's|\(share/scwrypts\).*$|\1|p')"

[ ${__SCWRYPTS_ROOT} ] && [ -d "${__SCWRYPTS_ROOT}" ] || {
	echo "cannot determine scwrypts root path for current installation; aborting"
	exit 1
}

[ -f "${__SCWRYPTS_ROOT}/MANAGED_BY" ] \
	&& readonly SCWRYPTS_INSTALLATION_TYPE=$(cat "${__SCWRYPTS_ROOT}/MANAGED_BY") \
	|| readonly SCWRYPTS_INSTALLATION_TYPE=manual \
	;

#####################################################################

#
# this is like a manual "use" invocation, but the import driver relies
# on this file, so here we go ahead and do it by hand once
#
# equivalent to "use utils"
# (which is unnecessary since utils are ALWAYS loaded with import.driver.zsh)
#
# normally more logic is necessary for "use", but utils.module.zsh is a
# special module which supports direct-sourcing from any zsh environment
#
source "${__SCWRYPTS_ROOT}/zsh/utils/utils.module.zsh"
SCWRYPTS_LIBRARY_LOADED__scwrypts__utils=true

#####################################################################
### scwrypts global configuration ###################################
#####################################################################

readonly SCWRYPTS_CONFIG_PATH="${XDG_CONFIG_HOME:-${HOME}/.config}/scwrypts"
readonly SCWRYPTS_ENV_PATH="${SCWRYPTS_CONFIG_PATH}/environments"

readonly SCWRYPTS_DATA_PATH="${XDG_DATA_HOME:-${HOME}/.local/share}/scwrypts"

readonly SCWRYPTS_STATE_PATH="${XDG_STATE_HOME:-${HOME}/.local/state}/scwrypts"
readonly SCWRYPTS_LOG_PATH="${SCWRYPTS_STATE_PATH}/logs"

if [[ -d /tmp ]]
then
	readonly SCWRYPTS_TEMP_PATH="/tmp/scwrypts/${SCWRYPTS_RUNTIME_ID}"
	readonly SCWRYPTS_TEMP_PATH_SOCKET="/tmp/scwrypts/socket"
else
	readonly SCWRYPTS_TEMP_PATH="${XDG_RUNTIME_DIR:-/run/user/${UID}}/scwrypts/${SCWRYPTS_RUNTIME_ID}"
	readonly SCWRYPTS_TEMP_PATH_SOCKET="${XDG_RUNTIME_DIR:-/run/user/${UID}}/scwrypts/socket"
fi

readonly SCWRYPTS_CACHE_PATH__runtime="${SCWRYPTS_TEMP_PATH}/cache"
readonly SCWRYPTS_CACHE_PATH__persistent="${SCWRYPTS_TEMP_PATH_SOCKET}/cache"

mkdir -p -- \
	"${SCWRYPTS_CONFIG_PATH}" \
	"${SCWRYPTS_ENV_PATH}" \
	"${SCWRYPTS_DATA_PATH}" \
	"${SCWRYPTS_STATE_PATH}" \
	"${SCWRYPTS_LOG_PATH}" \
	"${SCWRYPTS_TEMP_PATH}" \
	"${SCWRYPTS_TEMP_PATH_SOCKET}" \
	"${SCWRYPTS_CACHE_PATH__runtime}" \
	"${SCWRYPTS_CACHE_PATH__persistent}" \
	;

DEFAULT_CONFIG="${__SCWRYPTS_ROOT}/zsh/config.user.zsh"
source "${DEFAULT_CONFIG}"

USER_CONFIG_OVERRIDES="${SCWRYPTS_CONFIG_PATH}/config.zsh"

[ ! -f "${USER_CONFIG_OVERRIDES}" ] && {
	mkdir -p $(dirname "${USER_CONFIG_OVERRIDES}")
	cp "${DEFAULT_CONFIG}" "${USER_CONFIG_OVERRIDES}"
}

source "${USER_CONFIG_OVERRIDES}"
source "${__SCWRYPTS_ROOT}/zsh/config.global.zsh"

#####################################################################
### load groups and plugins #########################################
#####################################################################

SCWRYPTS_GROUPS=()

command -v echo.warning &>/dev/null || echo.warning() { echo "echo.warning : $@" >&2; }
command -v echo.error   &>/dev/null || echo.error()   { echo "echo.error   : $@" >&2; return 1; }

__SCWRYPTS_GROUP_LOADERS=(
	"${__SCWRYPTS_ROOT}/scwrypts.scwrypts.zsh"
)

[ "${GITHUB_WORKSPACE}" ] && [ ! "${SCWRYPTS_GITHUB_NO_AUTOLOAD}" ] && {
	SCWRYPTS_GROUP_DIRS+=("${GITHUB_WORKSPACE}")
}

for __SCWRYPTS_GROUP_DIR in ${SCWRYPTS_GROUP_DIRS[@]}
do
	[ -d "${__SCWRYPTS_GROUP_DIR}" ] || continue
	for __SCWRYPTS_GROUP_LOADER in $(find "${__SCWRYPTS_GROUP_DIR}" -type f -name \*scwrypts.zsh)
	do
		__SCWRYPTS_GROUP_LOADERS+=("${__SCWRYPTS_GROUP_LOADER}")
	done
done

scwrypts.config.group() {
	local GROUP_NAME="$1"
	local CONFIG_KEY="$2"

	[ "$GROUP_NAME" ] && [ "$CONFIG_KEY" ] \
		|| return 1

	echo ${(P)$(echo SCWRYPTS_GROUP_CONFIGURATION__${GROUP_NAME}__${CONFIG_KEY})}
}

for __SCWRYPTS_GROUP_LOADER in ${__SCWRYPTS_GROUP_LOADERS}
do
	__SCWRYPTS_GROUP_LOADER_REALPATH="$(readlink -f -- "${__SCWRYPTS_GROUP_LOADER}")"

	[ -f "${__SCWRYPTS_GROUP_LOADER_REALPATH}" ] || {
		echo.warning "error loading group '${__SCWRYPTS_GROUP_LOADER}': cannot read file"
		continue
	}

	__SCWRYPTS_GROUP_NAME="$(\
		basename -- "${__SCWRYPTS_GROUP_LOADER_REALPATH}" \
			| sed -n 's/^\([a-z][a-z0-9_]*[a-z0-9]\).scwrypts.zsh$/\1/p' \
	)"

	[ "$__SCWRYPTS_GROUP_NAME" ] || {
		echo.warning "unable to load group '${__SCWRYPTS_GROUP_LOADER_REALPATH}': invalid group name" >&2
		continue
	}

	scwryptsgroup="SCWRYPTS_GROUP_CONFIGURATION__${__SCWRYPTS_GROUP_NAME}"
	scwryptsgrouproot="$(dirname -- "${__SCWRYPTS_GROUP_LOADER_REALPATH}")"

	case "$(scwrypts.config.group "${__SCWRYPTS_GROUP_NAME}" loaded)" in
		( false ) ;;  # not loaded -> proceed normally
		( true )
			[[ "$(scwrypts.config.group "${__SCWRYPTS_GROUP_NAME}" root)" == "${scwryptsgrouproot}" ]] \
				|| echo.warning "unable to load unable to load group '${__SCWRYPTS_GROUP_NAME}': duplicate name"

			continue
			;;
	esac

	: \
		&& readonly ${scwryptsgroup}__root="${scwryptsgrouproot}" \
		&& source "${__SCWRYPTS_GROUP_LOADER_REALPATH}" \
		&& SCWRYPTS_GROUPS+=(${__SCWRYPTS_GROUP_NAME}) \
		&& readonly ${scwryptsgroup}__loaded=true \
		|| echo.warning "error encountered when loading group '${__SCWRYPTS_GROUP_NAME}'" \
		;

	[ ! "$(scwrypts.config.group ${__SCWRYPTS_GROUP_NAME} zshlibrary)" ] && {
		case $(scwrypts.config.group ${__SCWRYPTS_GROUP_NAME} type) in
			( zsh )
				[ -d "${scwryptsgrouproot}/lib" ] \
					&& readonly ${scwryptsgroup}__zshlibrary="${scwryptsgrouproot}/lib" \
					|| readonly ${scwryptsgroup}__zshlibrary="${scwryptsgrouproot}" \
					;
				;;
			( '' )
				[ -d "${scwryptsgrouproot}/zsh/lib" ] \
					&& readonly ${scwryptsgroup}__zshlibrary="${scwryptsgrouproot}/zsh/lib" \
					|| readonly ${scwryptsgroup}__zshlibrary="${scwryptsgrouproot}/zsh" \
					;
				;;
		esac
	}
done

[[ ${SCWRYPTS_GROUPS[1]} =~ ^scwrypts$ ]] \
	|| echo.error "encountered error when loading essential group 'scwrypts'; aborting" \
	|| exit 69

#####################################################################
### cleanup #########################################################
#####################################################################

unset __SCWRYPTS_ROOT  # you should now use '$(scwrypts.config.group scwrypts root)'

unset \
	__SCWRYPTS_GROUP_LOADER __SCWRYPTS_GROUP_LOADERS __SCWRYPTS_GROUP_LOADER_REALPATH \
	__SCWRYPTS_GROUP_DIR SCWRYPTS_GROUP_DIRS \
	__SCWRYPTS_GROUP_NAME \
	scwryptsgroup scwryptsgrouproot \
	;

__SCWRYPT=1  # arbitrary; indicates currently inside a scwrypt
